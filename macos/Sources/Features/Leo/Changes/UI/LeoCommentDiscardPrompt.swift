import AppKit

/// "Discard this comment?": the question Esc and Cancel ask before a box with words in it closes.
enum LeoCommentDiscardPrompt {
    static let title = "Discard this comment?"

    /// The sheet: Keep (the default, so a stray Return keeps the words) or Discard.
    @MainActor static func alert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "What you typed will be lost."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Keep")
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        return alert
    }

    /// Asks as a sheet on `window`, or as a dialog without one; true to discard.
    @MainActor static func confirm(in window: NSWindow?) async -> Bool {
        let alert = alert()
        guard let window else { return alert.runModal() == .alertSecondButtonReturn }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0 == .alertSecondButtonReturn) }
        }
    }
}
