import AppKit
import LeoKit

/// Editing in the diff and Revert (spec): the new side takes typing when it
/// is the working file's document and `LeoDiffEditRule` allows it; ⌘S saves
/// that document through its conflict check; a hunk's Revert goes through
/// `LeoHunkReverter`. `revertHunk(at:)` is the one entry point the header's
/// action slot calls.
extension LeoDiffViewController {
    static let deletedFileRevertReason = "This file was deleted: there is nothing to revert into"
    static let headUnreadableMessage = "HEAD's version of this file can't be read. Nothing was reverted."
    static let saveConflictMessage = "This file changed on disk. Open it in the editor to resolve."

    /// The facts the edit rule reads, for what is shown now (`hidesWhitespace`
    /// overrides the model's while its change is still being published).
    func editContext(hidesWhitespace: Bool? = nil) -> LeoDiffEditRule.Context? {
        guard let content else { return nil }
        return LeoDiffEditRule.Context(
            scope: content.scope, isInline: false, hidesWhitespace: hidesWhitespace ?? dependencies.model.hideWhitespace,
            isLossyPath: LeoDiffLoader.isLossy(content.file))
    }

    /// Whether the new side takes typing: the working file's document, writable,
    /// in a scope and view the rule allows.
    func isNewSideEditable(hidesWhitespace: Bool? = nil) -> Bool {
        guard let document = content?.document, !document.isReadOnly,
            let context = editContext(hidesWhitespace: hidesWhitespace)
        else { return false }
        return LeoDiffEditRule.readOnlyReason(context) == nil
    }

    /// "Edited by you · unsaved" is showing.
    var showsEditedChip: Bool { fileHeader.isEditedShown }

    /// Whether hunk `index`'s Revert shows and works, and why not.
    func revertAvailability(at index: Int, hidesWhitespace: Bool? = nil) -> LeoHunkRevertAvailability {
        guard let content, hunks.indices.contains(index), let context = editContext(hidesWhitespace: hidesWhitespace) else { return .hidden }
        let availability = LeoDiffEditRule.revert(context, stageState: content.scope == .uncommitted ? stageStates[index] : nil)
        if availability == .enabled, content.document == nil { return .disabled(Self.deletedFileRevertReason) }
        return availability
    }

    /// Reads the rule again (an option changed, stage states arrived): the new
    /// side's typing and every header's Revert.
    func updateEditability(hidesWhitespace: Bool? = nil) {
        newSide?.textView.isEditable = isNewSideEditable(hidesWhitespace: hidesWhitespace)
        for (index, header) in headerViews.enumerated() {
            header.setRevert(revertAvailability(at: index, hidesWhitespace: hidesWhitespace))
        }
    }

    /// In Uncommitted, works out each hunk's stage state (index against HEAD and
    /// the shown text) off the main actor; Revert waits for it.
    func refreshStageStates() {
        stageTask?.cancel()
        stageTask = nil
        stageStates = [:]
        guard let content, content.scope == .uncommitted, let index = content.indexText, let shown = shownText else { return }
        let hunks = hunks
        let head = content.oldText
        stageTask = Task { [weak self] in
            let states = await Task.detached(priority: .userInitiated) {
                hunks.map { try? LeoHunkClassifier.stageState(hunk: $0, head: head, index: index, worktree: shown) }
            }.value
            guard let self, !Task.isCancelled, self.hunks == hunks else { return }
            for (hunk, state) in states.enumerated() { if let state { stageStates[hunk] = state } }
            updateEditability()
        }
    }

    // MARK: - Revert

    /// Reverts hunk `index` (the header's Revert). Uncommitted waits for the
    /// stage states; All changes tells a committed hunk (back to the merge-base)
    /// from an uncommitted or mixed one (back to HEAD only).
    func revertHunk(at index: Int) async {
        guard let content, let document = content.document, let shown = shownText, hunks.indices.contains(index) else { return }
        let hunk = hunks[index]
        if content.scope == .uncommitted { await stageTask?.value }
        // The diff may have moved on while the stage states were worked out.
        guard self.content?.document === document, hunks.indices.contains(index), hunks[index] == hunk,
            revertAvailability(at: index) == .enabled
        else { return }
        revertNoticeLine = max(1, LeoPatchBuilder.changedRange(of: hunk, side: .new).lowerBound)
        var head: String?
        if content.scope == .allChanges {
            guard let headText = content.headText else { return reverter.fail(Self.headUnreadableMessage) }
            let base = content.oldText
            let origin = await Task.detached(priority: .userInitiated) {
                (try? LeoHunkClassifier.origin(hunk: hunk, mergeBase: base, head: headText, worktree: shown)) ?? .mixed
            }.value
            head = origin == .committed ? nil : headText
        }
        await reverter.revert(LeoHunkReverter.Request(hunk: hunk, base: content.oldText, head: head, shown: shown), in: document)
    }

    /// The notice's Undo.
    func undoRevert() async {
        await reverter.undo()
    }

    var revertNotice: LeoHunkReverter.Notice? { reverter.notice }

    /// The notice's Open in Editor: the file at the hunk's first changed line.
    func openRevertNoticeInEditor() {
        guard let path else { return }
        dependencies.openInEditor(path, revertNoticeLine)
        reverter.dismiss()
    }

    func noticeAction() {
        if reverter.notice == .reverted {
            Task { await undoRevert() }
        } else {
            openRevertNoticeInEditor()
        }
    }

    func showNotice(_ notice: LeoHunkReverter.Notice?) {
        noticeView.isHidden = notice == nil
        if let notice { noticeView.show(notice) }
    }

    // MARK: - Saving

    /// File ▸ Save (⌘S) while the diff has focus: the working file's document,
    /// through its conflict check. A conflict is bannered in the editor and
    /// noted here.
    @IBAction func saveDocument(_ sender: Any?) {
        guard let document = content?.document else { return NSSound.beep() }
        Task { [weak self] in
            switch await document.save() {
            case .readOnly: NSSound.beep()
            case .needsResolution, .conflict: self?.reverter.fail(Self.saveConflictMessage)
            case .failed(let message): self?.reverter.fail(message)
            case .saved, .unchanged: break
            }
        }
    }
}

extension LeoDiffViewController: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard item.action == #selector(saveDocument(_:)) else { return true }
        return content?.document.map { !$0.isReadOnly } ?? false
    }
}
