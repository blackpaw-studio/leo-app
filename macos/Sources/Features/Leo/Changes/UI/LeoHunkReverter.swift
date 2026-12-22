import Combine
import Foundation
import LeoKit

/// Reverts one hunk of a diff into the file's document (spec, Revert). A
/// clean document is reverted and saved at once through its conflict-checked
/// write, and "Reverted · Undo" offers the text back, until the file changes
/// again. A dirty one gets an ordinary undoable edit, and nothing is saved.
/// Nothing is written over a file that changed since the diff was worked out:
/// the write expects both the text the hunk was computed from and the disk
/// version that text was read at.
@MainActor
final class LeoHunkReverter {
    enum Notice: Equatable {
        /// A clean file was reverted and saved; Undo saves the text from before.
        case reverted
        /// The hunk's lines aren't in the file as the diff showed them.
        case noLongerApplies
        /// The revert was saved, but the buffer was typed into while it was written:
        /// those edits stay unsaved, and there is no Undo.
        case editsPending
        /// A turn's hunk went into a buffer that already had unsaved edits, so nothing was saved.
        case revertedUnsaved
        case failed(String)

        var text: String {
            switch self {
            case .reverted: "Reverted"
            case .noLongerApplies: "This hunk no longer applies."
            case .editsPending: "Reverted on disk; your newer edits aren't saved"
            case .revertedUnsaved: "Reverted in the editor, not saved"
            case .failed(let message): message
            }
        }

        var actionTitle: String { self == .reverted ? "Undo" : "Open in Editor" }
    }

    /// One hunk to revert, and what its diff was worked out from.
    struct Request {
        let hunk: LeoHunk
        /// The diff's old side: merge-base in All changes, HEAD in Uncommitted.
        let base: String
        /// HEAD, when only the edits since HEAD go (an uncommitted or mixed hunk in All changes).
        let head: String?
        /// The worktree text the hunk was computed from (never the text now).
        let shown: String
        /// The text the write replaces, and Undo puts back; nil when that is `shown`. A turn's diff
        /// shows the turn's end, so it passes the file as it is now.
        var expecting: String?
    }

    static let undoActionName = "Revert Hunk"
    static let changedOnDiskMessage = "This file changed on disk. Nothing was reverted."
    static let readOnlyMessage = "This file is read-only."

    private(set) var notice: Notice? {
        didSet { if notice != oldValue { onNoticeChange(notice) } }
    }
    var onNoticeChange: (Notice?) -> Void = { _ in }

    /// What Undo puts back: the text before, over exactly the reverted text at the version written.
    private struct UndoEntry {
        let document: LeoEditorDocument
        let previous: String
        let reverted: String
        let version: LeoFileVersion
    }

    private var undoEntry: UndoEntry?
    private var watches: Set<AnyCancellable> = []

    var canUndo: Bool { undoEntry != nil }

    func revert(_ request: Request, in document: LeoEditorDocument) async {
        forgetUndo()
        guard !document.isReadOnly else { return notice = .failed(Self.readOnlyMessage) }
        let result = LeoHunkRevert.revert(request.hunk, base: request.base, head: request.head, shown: request.shown, current: document.text)
        guard case .applied(let reverted) = result else { return notice = .noLongerApplies }
        if document.isDirty {
            document.buffer.replaceUndoably(with: reverted, actionName: Self.undoActionName)
            // A turn's diff is fixed; the others show the buffer, and so the revert.
            guard request.expecting != nil else { return notice = nil }
            notice = .revertedUnsaved
            watch(document) { [weak self] in
                if self?.notice == .revertedUnsaved { self?.notice = nil }
            }
            return
        }
        let expecting = request.expecting ?? request.shown
        switch await document.replaceSaved(with: reverted, expecting: expecting) {
        case .saved(let version):
            remember(UndoEntry(document: document, previous: expecting, reverted: reverted, version: version))
            notice = .reverted
        case .savedWithEditsPending: notice = .editsPending
        case .stale: notice = .noLongerApplies
        case .conflict: notice = .failed(Self.changedOnDiskMessage)
        case .failed(let message): notice = .failed(message)
        }
    }

    /// Saves the text from before the revert, with the same checks: only over the reverted
    /// text, at the version the revert wrote.
    func undo() async {
        guard let entry = undoEntry else { return }
        forgetUndo()
        switch await entry.document.replaceSaved(with: entry.previous, expecting: entry.reverted, version: entry.version) {
        case .saved, .savedWithEditsPending, .stale: notice = nil
        case .conflict: notice = .failed(Self.changedOnDiskMessage)
        case .failed(let message): notice = .failed(message)
        }
    }

    /// A message about a hunk the caller couldn't revert.
    func fail(_ message: String) {
        forgetUndo()
        notice = .failed(message)
    }

    func dismiss() {
        forgetUndo()
        notice = nil
    }

    /// Undo stays until the file changes again: an edit, a reload or a save.
    private func remember(_ entry: UndoEntry) {
        undoEntry = entry
        watch(entry.document) { [weak self] in
            guard let self else { return }
            forgetUndo()
            if notice == .reverted { notice = nil }
        }
    }

    private func watch(_ document: LeoEditorDocument, changed: @escaping () -> Void) {
        document.buffer.textEdits.sink { _ in changed() }.store(in: &watches)
        document.$contentRevision.dropFirst().sink { _ in changed() }.store(in: &watches)
        document.didSave.sink { changed() }.store(in: &watches)
    }

    private func forgetUndo() {
        undoEntry = nil
        watches = []
    }
}
