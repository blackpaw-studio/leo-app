import Combine
import Foundation
import LeoKit

/// Keeps the Result buffer and the merge session in step (the session's
/// contract for the view). The user's edits in the Result reach
/// `session.apply`, and only those. An arrow goes through `session.choose`
/// and lands as ONE custom undo action of its own; its undo and redo apply
/// the inverse or the edit to the buffer and restore the session's snapshot,
/// never through `apply` (which would mark the conflict edited).
@MainActor
final class LeoMergeResultEditor {
    static let arrowActionName = "Choose Side"

    let buffer: LeoEditorBuffer
    private(set) var session: LeoMergeSession
    /// The session changed: an edit, an arrow, its undo or redo, an update.
    var onChange: (() -> Void)?
    /// Set while the session drives the buffer, so its edit isn't the user's.
    private var isDriving = false
    /// The arrows' undo actions' target: Update removes exactly these.
    private let arrowTarget = LeoMergeArrowUndoTarget()
    private var edits: AnyCancellable?

    init(session: LeoMergeSession, buffer: LeoEditorBuffer) {
        self.session = session
        self.buffer = buffer
        buffer.setText(session.text)
        buffer.undoManager.removeAllActions()
        edits = buffer.textEdits.sink { [weak self] edit in self?.userEdited(edit) }
    }

    /// Takes `side` for conflict `id` in the Result, as one undoable edit.
    func choose(_ side: LeoMergeSession.Side, for id: LeoMergeResult.ConflictID) {
        let change = session.choose(side, for: id)
        guard !change.edit.range.isEmpty || !change.edit.replacement.isEmpty else {
            // The Result already held the side's lines: the choice alone.
            return registerArrow(change)
        }
        buffer.breakUndoCoalescing()
        drive { buffer.applyUnregistered(change.edit) }
        registerArrow(change)
        buffer.breakUndoCoalescing()
    }

    /// The agent's file changed again: re-merges with `theirs` (`session`
    /// is the re-merged one, built off the main actor), and the Result shows
    /// it, every choice and edit discarded, with nothing left to undo.
    func update(to session: LeoMergeSession) {
        buffer.undoManager.removeAllActions(withTarget: arrowTarget)
        self.session = session
        drive { buffer.setText(session.text) }
        // The typing undo would land on text that is gone.
        buffer.undoManager.removeAllActions()
        onChange?()
    }

    func selectNextConflict() {
        session.selectNextConflict()
        onChange?()
    }

    func selectPreviousConflict() {
        session.selectPreviousConflict()
        onChange?()
    }

    // MARK: - Arrow undo

    /// One undo action for `change`: applies its inverse and puts the
    /// session back, then registers the redo.
    private func registerArrow(_ change: LeoMergeSession.ArrowChange) {
        buffer.registerUndo(withTarget: arrowTarget, actionName: Self.arrowActionName) { [weak self] _ in self?.undoArrow(change) }
        onChange?()
    }

    private func undoArrow(_ change: LeoMergeSession.ArrowChange) {
        assert(buffer.text == change.after.text, "an arrow's undo runs on the text the arrow left")
        buffer.breakUndoCoalescing()
        drive { buffer.applyUnregistered(change.inverse) }
        session.undo(change)
        buffer.registerUndo(withTarget: arrowTarget, actionName: Self.arrowActionName) { [weak self] _ in self?.redoArrow(change) }
        buffer.breakUndoCoalescing()
        onChange?()
    }

    private func redoArrow(_ change: LeoMergeSession.ArrowChange) {
        assert(buffer.text == change.before.text, "an arrow's redo runs on the text from before it")
        buffer.breakUndoCoalescing()
        drive { buffer.applyUnregistered(change.edit) }
        session.redo(change)
        buffer.registerUndo(withTarget: arrowTarget, actionName: Self.arrowActionName) { [weak self] _ in self?.undoArrow(change) }
        buffer.breakUndoCoalescing()
        onChange?()
    }

    // MARK: - Edits

    /// The session's own edit to the buffer (made with undo off): not the user's.
    private func drive(_ edit: () -> Void) {
        isDriving = true
        defer { isDriving = false }
        edit()
    }

    /// A user edit (typing, paste, its undo): the session follows it.
    private func userEdited(_ edit: LeoTextEditObserver.Edit) {
        guard !isDriving else { return }
        let text = buffer.textStorage.mutableString
        let replaced = edit.range.length - edit.delta
        guard replaced >= 0, NSMaxRange(edit.range) <= text.length else { return }
        session.apply(LeoLineEdit(
            range: edit.range.location..<(edit.range.location + replaced), replacement: text.substring(with: edit.range)))
        assert(session.text == buffer.text, "the session's text follows the Result's")
        onChange?()
    }
}

/// The target of the merge view's arrow undo actions.
@MainActor
final class LeoMergeArrowUndoTarget {}
