import AppKit
import LeoKit

/// What the status bar and jump bar show that isn't the caret: guessed from the text, or
/// asked of git and the grammar.
struct LeoPaneStatusDetails: Equatable {
    var indentation = LeoIndentation.spaces(4)
    var lineEndings = LeoLineEndings.Style.lf
    var branch: String?
    var enclosing: [String] = []
    var outline: [LeoJumpBar.OutlineEntry] = []
}

/// The pane's status bar and jump bar follow the file on screen and its caret.
extension LeoEditorPaneViewController {
    /// Past this a file doesn't get its indentation, endings and symbols re-read on a pause.
    static let statusRescanLimit = LeoEditorHighlighting.symbolsLimit
    /// The pause after the last keystroke or caret move before the symbols are looked up again.
    static let statusPause: Duration = .milliseconds(250)

    /// A document came on screen (or was replaced, or the window became key): read everything.
    func refreshStatus(for document: LeoEditorDocument?) {
        statusTask?.cancel()
        branchTask?.cancel()
        outlineTask?.cancel()
        guard let document, !document.isPreview else {
            statusBar.update(nil)
            jumpBar.update(nil, hasOutline: false)
            return
        }
        // Another file's branch, symbols and caret context don't carry over.
        if statusFile != document.fileID {
            statusFile = document.fileID
            statusDetails = LeoPaneStatusDetails()
        }
        rescanStatusDetails(for: document)
        updateStatus()
        // The grammar may still be compiling: list the symbols once it is ready.
        if let symbolsObserver { NotificationCenter.default.removeObserver(symbolsObserver) }
        symbolsObserver = NotificationCenter.default.addObserver(
            forName: LeoEditorHighlighting.documentOpened, object: document.buffer, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.scheduleStatusRescan() } }
        let fileID = document.fileID
        let bars = model.store.changeBars
        branchTask = Task { [weak self] in
            let branch = await bars?.branch(for: fileID)
            guard !Task.isCancelled, let self, self.shownDocumentID == fileID else { return }
            self.statusDetails.branch = branch
            self.updateStatus()
        }
    }

    /// The caret moved: the cheap parts now, the symbols after a pause.
    func updateCaretStatus() {
        guard let document = model.document, !document.isPreview else { return }
        updateStatus()
        scheduleStatusRescan()
    }

    func scheduleStatusRescan() {
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            try? await Task.sleep(for: Self.statusPause)
            guard !Task.isCancelled, let self, let document = self.model.document, !document.isPreview else { return }
            self.rescanStatusDetails(for: document)
            self.updateStatus()
        }
    }

    private func rescanStatusDetails(for document: LeoEditorDocument) {
        let buffer = document.buffer
        if buffer.textStorage.length <= Self.statusRescanLimit {
            let text = buffer.text
            statusDetails.indentation = LeoIndentationGuess.guess(text)
            statusDetails.lineEndings = LeoLineEndings.detect(text)
        } else {
            // Too big to read on a pause: show the defaults, never the previous file's.
            let unscanned = LeoPaneStatusDetails()
            statusDetails.indentation = unscanned.indentation
            statusDetails.lineEndings = unscanned.lineEndings
        }
        // The symbols come from a parse off the main actor, cached per revision: a caret move
        // answers from the cache, and a result an edit overtook is dropped (the next pause asks again).
        outlineTask?.cancel()
        outlineTask = Task { [weak self] in
            guard let outline = await buffer.highlighting.outline(), !Task.isCancelled, let self,
                  self.model.document === document else { return }
            self.statusDetails.outline = outline.symbols.map {
                .init(
                    name: $0.name, kind: $0.kind, line: $0.line, container: $0.container, containerKind: $0.containerKind,
                    signature: $0.signature, nameInSignature: $0.nameInSignature)
            }
            self.statusDetails.enclosing = outline.enclosing(at: self.textView.selectedRange().location).map(\.name)
            self.updateStatus()
        }
    }

    func updateStatus() {
        guard let document = model.document, !document.isPreview else { return }
        let position = LeoEditorStatus.position(of: textView.selectedRange().location, in: textView.lineIndex)
        let isOffline = model.store.changeBars?.isOffline(document.fileID) ?? false
        statusBar.update(LeoEditorStatus(
            branch: statusDetails.branch,
            machine: LeoEditorStatus.machineText(
                host: document.fileID.host, isOffline: isOffline, isPendingSave: document.isPendingSave),
            line: position.line, column: position.column, indentation: statusDetails.indentation,
            lineEndings: statusDetails.lineEndings, language: document.language.displayName, cursorCount: textView.cursorCount,
            warning: LeoEditorStatus.Warning(
                isChangedOnDisk: document.diskState == .changed, isDeletedOnDisk: document.diskState == .deleted,
                isDirty: document.isDirty)))
        jumpBar.update(
            LeoJumpBar.segments(
                path: document.fileID.path, host: document.fileID.host, workspaceRoot: model.store.workspaceRoot(),
                enclosing: statusDetails.enclosing, home: document.fileID.host == .local ? NSHomeDirectory() : nil),
            hasOutline: !statusDetails.outline.isEmpty)
    }

    // MARK: - Outline popover

    func openOutline(from anchor: NSView) {
        let sections = LeoJumpBar.outline(statusDetails.outline)
        guard !sections.isEmpty else { return }
        outlinePopover?.close()
        let controller = LeoSymbolOutlineViewController(sections: sections)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = controller
        controller.onSelect = { [weak self, weak popover] line in
            popover?.close()
            self?.textView.reveal(line: line + 1, column: nil)
            self?.focusText()
        }
        outlinePopover = popover
        // Below the find bar when it is showing, so the popover never covers it (mockup 02).
        if let findBar = contentHost.findBar, findBar.isShown {
            popover.show(relativeTo: findBar.bounds, of: findBar, preferredEdge: .minY)
        } else {
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        }
    }
}
