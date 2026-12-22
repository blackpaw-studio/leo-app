import AppKit

/// What to tell the user about an Undo or Redo that didn't simply work.
struct LeoTurnChangeNotice: Equatable {
    var title: String
    var message: String
    var paths: [String] = []
    var offersRedo = false

    /// Nil when there is nothing to say: it worked, or it was never asked for.
    static func of(_ outcome: LeoTurnChangeOutcome, isRedo: Bool) -> LeoTurnChangeNotice? {
        let verb = isRedo ? "redo" : "undo"
        return switch outcome {
        case .done, .cancelled: nil
        case .refused(let reason): LeoTurnChangeNotice(title: "Couldn\u{2019}t \(verb) the turn", message: reason)
        case .drifted(let paths):
            LeoTurnChangeNotice(
                title: "Couldn\u{2019}t \(verb) the turn",
                message: "Nothing was changed. These files were edited since, so they were left as they are.", paths: paths)
        case .partial(let paths, let canRedo):
            LeoTurnChangeNotice(
                title: "Only part of the turn was restored", message: "These files weren\u{2019}t restored.", paths: paths,
                offersRedo: canRedo)
        }
    }
}

/// How the diff host asks about and reports an Undo Turn: sheets in the app, closures in tests.
struct LeoTurnUndoPresenter {
    /// Whether to go ahead.
    var confirm: @MainActor (LeoTurnUndoPrompt, NSWindow?) async -> Bool
    /// Whether the user chose Redo on the notice.
    var report: @MainActor (LeoTurnChangeNotice, NSWindow?) async -> Bool

    static var sheets: LeoTurnUndoPresenter {
        LeoTurnUndoPresenter(
            confirm: { await ask(LeoTurnUndoSheets.confirmation($0), in: $1) },
            report: { notice, window in await ask(LeoTurnUndoSheets.alert(notice), in: window) && notice.offersRedo })
    }

    /// As a sheet on `window`; true for the first button.
    @MainActor private static func ask(_ alert: NSAlert, in window: NSWindow?) async -> Bool {
        guard let window else { return alert.runModal() == .alertFirstButtonReturn }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0 == .alertFirstButtonReturn) }
        }
    }
}

@MainActor enum LeoTurnUndoSheets {
    private static let listSize = NSSize(width: 420, height: 140)

    /// Undo writes over files: destructive, and never the Return-key default.
    static func confirmation(_ prompt: LeoTurnUndoPrompt) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Undo this turn?"
        let files = prompt.fileCount == 1 ? "1 file goes" : "\(prompt.fileCount) files go"
        alert.informativeText = "\(files) back to how things were before it. Files the turn created are deleted."
        alert.alertStyle = .warning
        let undo = alert.addButton(withTitle: "Undo Turn")
        undo.hasDestructiveAction = true
        undo.keyEquivalent = ""
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = pathList(prompt.paths)
        return alert
    }

    static func alert(_ notice: LeoTurnChangeNotice) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = notice.title
        alert.informativeText = notice.message
        alert.alertStyle = .warning
        if notice.offersRedo {
            alert.addButton(withTitle: "Redo").keyEquivalent = ""
        }
        // Return dismisses: redoing is never the default.
        alert.addButton(withTitle: "OK").keyEquivalent = "\r"
        if !notice.paths.isEmpty { alert.accessoryView = pathList(notice.paths) }
        return alert
    }

    /// Every path, one per line, scrolling past a few and selectable. A long one wraps: the end of a
    /// path is what tells files in one folder apart.
    private static func pathList(_ paths: [String]) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(origin: .zero, size: listSize)
        scroll.borderType = .bezelBorder
        if let text = scroll.documentView as? NSTextView {
            text.string = paths.joined(separator: "\n")
            text.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            text.isEditable = false
            text.textContainerInset = NSSize(width: 4, height: 4)
        }
        return scroll
    }
}
