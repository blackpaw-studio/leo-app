import Foundation
import LeoKit

/// The comment boxes of the review: opening, typing, adding, rewording and what each file shows. A
/// box is a comment in the shared review: a draft while it is typed, pending once added. So every
/// window on the agent shows the same boxes and a restart brings them back.
extension LeoChangesModel {
    // MARK: Opening

    /// The boxes open on the review: draft comments, and pending ones being reworded.
    var composers: [LeoCommentComposer] { draft.comments.compactMap(LeoCommentComposer.init(box:)) }

    /// A box below `line` (1-based) of `side`; nil when the diff doesn't show that line (a comment
    /// outside a hunk isn't allowed). Opening again on a line that already has a box gives that box.
    @discardableResult
    func openComposer(path: String, side: LeoReviewComment.Side, line: Int) -> LeoCommentComposer? {
        if let open = composers.first(where: { $0.kind == .new && $0.path == path && $0.side == side && $0.line == line }) { return open }
        guard let file = files.first(where: { $0.path == path }), file.state == .loaded,
            let anchor = LeoReviewAnchor.snapshot(line: line, side: side, in: file.diff)
        else { return nil }
        let comment = LeoReviewComment(
            path: path, side: side, line: line, lineText: anchor.text, contextBefore: anchor.before, contextAfter: anchor.after, body: "",
            state: .draft)
        focusRequest = comment.id
        session.openBox(comment, context: reviewContext)
        return composers.first { $0.id == comment.id }
    }

    /// A box to reword a pending comment, with its words in it; nil when the comment is gone.
    @discardableResult
    func editComposer(for commentID: UUID) -> LeoCommentComposer? {
        guard draft.comments.contains(where: { $0.id == commentID && $0.state == .pending }) else { return nil }
        focusRequest = commentID
        session.beginReword(commentID)
        return composers.first { $0.id == commentID }
    }

    /// The box that should take the caret now, once: the one just opened.
    func takeFocusRequest() -> UUID? {
        defer { focusRequest = nil }
        return focusRequest
    }

    // MARK: Typing and finishing

    func setComposerText(_ id: UUID, _ text: String) { session.setBoxText(id, text) }

    /// Closes the box and drops what was typed (a reworded comment keeps its words).
    func cancelComposer(_ id: UUID) { session.cancelBox(id) }

    /// Whether closing the box loses something: words typed in a new box, or a reword that differs
    /// from the comment. An empty box, or a reword left as it was, closes without asking.
    func composerNeedsDiscardConfirmation(_ id: UUID) -> Bool {
        guard let composer = composers.first(where: { $0.id == id }), composer.hasText else { return false }
        switch composer.kind {
        case .new: return true
        case .editing: return composer.text != draft.comments.first { $0.id == id }?.body
        }
    }

    /// Adds the typed words to the review (or rewords the comment) and closes the box. A box with
    /// nothing in it stays open.
    @discardableResult
    func submitComposer(_ id: UUID) -> Bool {
        guard let composer = composers.first(where: { $0.id == id }), composer.hasText else { return false }
        session.commitBox(id, context: reviewContext)
        return true
    }

    /// Boxes with words in them that are not in the review yet: the bar's "+ M draft". A reworded
    /// comment is already in the review.
    var draftCount: Int { composers.filter { $0.kind == .new && $0.hasText }.count }

    /// The comments in the review: the pending ones. Boxes are not in it until they are added.
    var pendingComments: [LeoReviewComment] { draft.comments.filter { $0.state == .pending } }

    // MARK: What a file shows

    /// The cards and boxes of `path`: the ones below their lines in line order (a card being
    /// reworded gives way to its box), and the outdated ones, whose line is gone, listed apart.
    func commentItems(for path: String) -> LeoCommentItems {
        let boxes = composers.filter { $0.path == path }
        let editing = Set(boxes.map(\.id))
        let cards = pendingComments.filter { $0.path == path && !editing.contains($0.id) }.map {
            LeoCommentItem(content: .card($0), side: $0.side, line: $0.line, isOutdated: $0.isOutdated)
        }
        // A box rewording a comment sits where the comment is now.
        let boxItems = boxes.map { LeoCommentItem(content: .composer($0), side: $0.side, line: $0.line, isOutdated: $0.isOutdated) }
        let all = cards + boxItems
        // Stable: boxes come after the cards on their line, in the order they were added.
        let placed = all.filter { !$0.isOutdated }.enumerated().sorted { lhs, rhs in
            (lhs.element.line, lhs.element.side == .new ? 1 : 0, lhs.offset) < (rhs.element.line, rhs.element.side == .new ? 1 : 0, rhs.offset)
        }.map(\.element)
        return LeoCommentItems(placed: placed, outdated: all.filter(\.isOutdated))
    }
}
