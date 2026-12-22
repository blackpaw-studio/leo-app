import AppKit
import LeoKit

/// Editing in the diff and Revert (spec): the new side takes typing when it is the working
/// file's document and `LeoHunkActions` allows it; ⌘S saves that document through its conflict
/// check; a hunk's Revert goes through `LeoHunkReverter`. `LeoHunkActions` is the one table for
/// what each hunk action may do; `LeoHunkGuard` is the one stale check before it acts.
/// `revertHunk(at:)` is the entry point the header's Revert calls.
extension LeoDiffViewController {
    static let headUnreadableMessage = "HEAD's version of this file can't be read. Nothing was reverted."
    static let saveConflictMessage = "This file changed on disk. Open it in the editor to resolve."

    /// Whether the new side takes typing: the working file's document, writable, in a scope and
    /// view the table allows. `hidesWhitespace` overrides the model's while its change is still
    /// being published.
    func isNewSideEditable(hidesWhitespace: Bool? = nil) -> Bool {
        guard let content, let document = content.document, !document.isReadOnly else { return false }
        return LeoHunkActions.editReadOnlyReason(
            scope: content.scope, isInline: viewMode == .inline, hidesWhitespace: hidesWhitespace ?? dependencies.model.hideWhitespace,
            isLossyPath: LeoDiffLoader.isLossy(content.file),
            offlineMachine: dependencies.model.isOffline ? dependencies.model.git.machineName : nil) == nil
    }

    /// "Edited by you · unsaved" is showing.
    var showsEditedChip: Bool { fileHeader.isEditedShown }

    /// Reads the table again (an option changed): the new side's typing and every header's actions.
    func updateEditability(hidesWhitespace: Bool? = nil) {
        newSide?.textView.isEditable = isNewSideEditable(hidesWhitespace: hidesWhitespace)
        updateHeaderActions(hidesWhitespace: hidesWhitespace)
    }

    /// Whether hunk `index`'s Revert is offered and enabled, and why not (nil reason when it is).
    func revertState(at index: Int) -> (isShown: Bool, reason: String?) {
        guard let content, hunks.indices.contains(index),
            let item = actionItems(for: index, content: content).first(where: { $0.action == .revert })
        else { return (false, nil) }
        return (true, item.disabledReason)
    }

    // MARK: - Git texts

    /// Reads the shown file's git texts again for the review's current change set.
    func refreshGitTexts() {
        guard let set = dependencies.model.changeSet else { return }
        refreshGitTexts(in: set)
    }

    /// The one off-main refresh after the index or HEAD may have moved (a stage, an unstage, a
    /// commit, a status change): HEAD for All changes' origins, the index (and the old side, which
    /// a commit moves) for Uncommitted's stage chips and Revert. A newer trigger drops the one in
    /// flight, so a burst of them reads once. A text that can't be read is unknown (no origins,
    /// Revert disabled).
    func refreshGitTexts(in set: LeoChangeSet) {
        gitTextsTask?.cancel()
        gitTextsTask = nil
        guard let content, let texts = dependencies.texts(),
            let file = set.files.first(where: { $0.path == content.file.path }), file.state == .loaded
        else { return }
        let scope = content.scope
        switch scope {
        case .commit, .turn: return  // fixed versions: nothing to read again
        case .allChanges, .uncommitted: break
        }
        let document = content.document
        let path = file.path
        gitTextsTask = Task { [weak self] in
            guard let read = await LeoDiffLoader.reloadGitTexts(of: file, scope: scope, in: set, texts: texts) else { return }
            guard let self, !Task.isCancelled, self.content?.scope == scope, self.content?.document === document,
                self.content?.file.path == path
            else { return }
            // A text that couldn't be read this time is unknown, not what it was: Stage and Revert wait
            // for a read that works. (The headers still show the chips they had until then.)
            let fresh = read
            // HEAD moved under the old side (a commit): load the file again.
            if scope == .uncommitted, fresh.old != self.content?.oldText {
                await load(path: path)
                return
            }
            setGitTexts(head: fresh.head, index: fresh.index)
        }
    }

    // MARK: - Revert

    /// Reverts hunk `index` (the header's Revert), if the table offers it. In Uncommitted the index
    /// is read again and `LeoHunkGuard` refuses a hunk that is staged or whose state can't be told.
    /// All changes tells a committed hunk (back to the merge-base) from an uncommitted or mixed
    /// one (back to HEAD only).
    func revertHunk(at index: Int) async {
        guard let content, let document = content.heldDocument, let shown = shownText, hunks.indices.contains(index) else { return }
        // The workspace moved and this diff hasn't been replaced yet: its file is the old tree's.
        guard content.isUnder(dependencies.model.pathRoot) else { return }
        let hunk = hunks[index]
        // The table decides whether Revert is offered: disabled until the stage state is known.
        guard revertState(at: index) == (true, nil) else { return }
        revertNoticeLine = max(1, LeoPatchBuilder.changedRange(of: hunk, side: .new).lowerBound)
        var head: String?
        var expecting: String?
        switch content.scope {
        case .uncommitted:
            let fresh = await currentIndexText(of: content)
            guard isShowing(hunk, at: index, of: document) else { return }
            let base = content.oldText
            let refusal = await Task.detached(priority: .userInitiated) {
                LeoHunkGuard.revertRefusal(hunk: hunk, head: base, freshIndex: fresh, worktree: shown)
            }.value
            if let refusal { return reverter.fail(refusal) }
        case .allChanges:
            guard let headText = content.headText else { return reverter.fail(Self.headUnreadableMessage) }
            let base = content.oldText
            let origin = await Task.detached(priority: .userInitiated) {
                (try? LeoHunkClassifier.origin(hunk: hunk, mergeBase: base, head: headText, worktree: shown)) ?? .mixed
            }.value
            head = origin == .committed ? nil : headText
        case .turn:
            // The new side is the turn's end, which the working file may have moved past: the hunk is
            // found in the file as it is now, and only over exactly that text is anything written.
            _ = await document.checkDisk()
            guard isShowing(hunk, at: index, of: document) else { return }
            expecting = document.text
        case .commit:
            return
        }
        await reverter.revert(
            LeoHunkReverter.Request(hunk: hunk, base: content.oldText, head: head, shown: shown, expecting: expecting), in: document)
    }

    private func isShowing(_ hunk: LeoHunk, at index: Int, of document: LeoEditorDocument) -> Bool {
        content?.heldDocument === document && hunks.indices.contains(index) && hunks[index] == hunk
    }

    /// The index's text as it is now (a fresh read, which every header then follows); nil when it
    /// can't be read.
    private func currentIndexText(of content: LeoDiffContent) async -> String? {
        guard let texts = dependencies.texts() else { return nil }
        let index = LeoDiffLoader.classifiable(try? await texts.index(of: content.file.diff))
        if self.content?.document === content.document { setGitTexts(head: self.content?.headText, index: index) }
        return index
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
            case .saved, .unchanged, .pending: break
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
