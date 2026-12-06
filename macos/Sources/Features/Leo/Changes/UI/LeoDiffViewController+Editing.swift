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

    /// Reads the shown file's HEAD (All changes) or index (Uncommitted) again,
    /// off the main actor, and takes what changed. One that can't be read is
    /// unknown: no origins, or Revert disabled.
    func refreshGitTexts(in set: LeoChangeSet) {
        gitTextsTask?.cancel()
        gitTextsTask = nil
        guard let content, let texts = dependencies.texts() else { return }
        let file = content.file.diff
        let scope = content.scope
        let document = content.document
        gitTextsTask = Task { [weak self] in
            let head: String?
            let index: String?
            switch scope {
            case .allChanges:
                head = LeoDiffLoader.classifiable(try? await texts.versions(of: file, in: set).head())
                index = nil
            case .uncommitted:
                head = nil
                index = LeoDiffLoader.classifiable(try? await texts.index(of: file))
            case .commit:
                return
            }
            guard let self, !Task.isCancelled, self.content?.scope == scope, self.content?.document === document,
                self.content?.file.path == file.path
            else { return }
            setGitTexts(head: head, index: index)
        }
    }

    // MARK: - Revert

    /// Reverts hunk `index` (the header's Revert). Uncommitted waits for the
    /// stage states, then reads the index again (it may have been staged since
    /// the last refresh); All changes tells a committed hunk (back to the
    /// merge-base) from an uncommitted or mixed one (back to HEAD only).
    func revertHunk(at index: Int) async {
        guard let content, let document = content.document, let shown = shownText, hunks.indices.contains(index) else { return }
        let hunk = hunks[index]
        if content.scope == .uncommitted { await stageTask?.value }
        // The diff may have moved on while the stage states were worked out.
        guard isShowing(hunk, at: index, of: document), revertAvailability(at: index) == .enabled else { return }
        revertNoticeLine = max(1, LeoPatchBuilder.changedRange(of: hunk, side: .new).lowerBound)
        var head: String?
        switch content.scope {
        case .uncommitted:
            let state = await currentStageState(of: hunk, in: content, shown: shown)
            guard isShowing(hunk, at: index, of: document) else { return }
            guard state == .unstaged else {
                return reverter.fail(state == nil ? LeoDiffEditRule.stageUnknownReason : LeoDiffEditRule.unstageFirstReason)
            }
        case .allChanges:
            guard let headText = content.headText else { return reverter.fail(Self.headUnreadableMessage) }
            let base = content.oldText
            let origin = await Task.detached(priority: .userInitiated) {
                (try? LeoHunkClassifier.origin(hunk: hunk, mergeBase: base, head: headText, worktree: shown)) ?? .mixed
            }.value
            head = origin == .committed ? nil : headText
        case .commit:
            return
        }
        await reverter.revert(LeoHunkReverter.Request(hunk: hunk, base: content.oldText, head: head, shown: shown), in: document)
    }

    private func isShowing(_ hunk: LeoHunk, at index: Int, of document: LeoEditorDocument) -> Bool {
        content?.document === document && hunks.indices.contains(index) && hunks[index] == hunk
    }

    /// The hunk's stage state from the index as it is now (a fresh read, which
    /// every header then follows); nil when it can't be told.
    private func currentStageState(of hunk: LeoHunk, in content: LeoDiffContent, shown: String) async -> LeoHunkStageState? {
        guard let texts = dependencies.texts() else { return nil }
        let index = LeoDiffLoader.classifiable(try? await texts.index(of: content.file.diff))
        if self.content?.document === content.document { setGitTexts(head: self.content?.headText, index: index) }
        guard let index else { return nil }
        let head = content.oldText
        return await Task.detached(priority: .userInitiated) {
            try? LeoHunkClassifier.stageState(hunk: hunk, head: head, index: index, worktree: shown)
        }.value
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
