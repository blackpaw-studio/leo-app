import Foundation
import LeoKit

/// The comment boxes of this window's review: opening, typing, adding, rewording and what each file shows.
extension LeoChangesModel {
    // MARK: Opening

    /// A box below `line` (1-based) of `side`; nil when the diff doesn't show that line (a comment
    /// outside a hunk isn't allowed). Opening again on a line that already has a box gives that box.
    @discardableResult
    func openComposer(path: String, side: LeoReviewComment.Side, line: Int) -> LeoCommentComposer? {
        if let open = composers.first(where: { $0.kind == .new && $0.path == path && $0.side == side && $0.line == line }) { return open }
        guard let file = files.first(where: { $0.path == path }), file.state == .loaded,
            let anchor = LeoReviewAnchor.snapshot(line: line, side: side, in: file.diff)
        else { return nil }
        let composer = LeoCommentComposer(
            id: UUID(), kind: .new, path: path, side: side, line: line, text: "", lineText: anchor.text,
            contextBefore: anchor.before, contextAfter: anchor.after)
        composers.append(composer)
        return composer
    }

    /// A box to reword a pending comment, with its words in it; nil when the comment is gone.
    @discardableResult
    func editComposer(for commentID: UUID) -> LeoCommentComposer? {
        if let open = composers.first(where: { $0.kind == .editing(commentID) }) { return open }
        guard let comment = draft.comments.first(where: { $0.id == commentID }) else { return nil }
        let composer = LeoCommentComposer(
            id: UUID(), kind: .editing(commentID), path: comment.path, side: comment.side, line: comment.line, text: comment.body,
            lineText: comment.lineText, contextBefore: comment.contextBefore, contextAfter: comment.contextAfter, isOutdated: comment.isOutdated)
        composers.append(composer)
        return composer
    }

    // MARK: Typing and finishing

    func setComposerText(_ id: UUID, _ text: String) {
        guard let index = composers.firstIndex(where: { $0.id == id }), composers[index].text != text else { return }
        composers[index].text = text
    }

    /// Closes the box and drops what was typed.
    func cancelComposer(_ id: UUID) {
        composers.removeAll { $0.id == id }
    }

    /// Adds the typed words to the review (or rewords the comment) and closes the box. A box with
    /// nothing in it stays open.
    @discardableResult
    func submitComposer(_ id: UUID) -> Bool {
        guard let composer = composers.first(where: { $0.id == id }), composer.hasText else { return false }
        switch composer.kind {
        case .new:
            let comment = LeoReviewComment(
                path: composer.path, side: composer.side, line: composer.line, lineText: composer.lineText,
                contextBefore: composer.contextBefore, contextAfter: composer.contextAfter, body: composer.text, state: .pending,
                isOutdated: composer.isOutdated)
            session.add(comment, context: reviewContext)
        case .editing(let commentID):
            session.editComment(commentID, body: composer.text)
        }
        composers.removeAll { $0.id == id }
        return true
    }

    /// Boxes with words in them that are not in the review yet: the bar's "+ M draft". A reworded
    /// comment is already in the review.
    var draftCount: Int { composers.filter { $0.kind == .new && $0.hasText }.count }

    // MARK: What a file shows

    /// The cards and boxes of `path`: the ones below their lines in line order (a card being
    /// reworded gives way to its box), and the outdated ones, whose line is gone, listed apart.
    func commentItems(for path: String) -> LeoCommentItems {
        let editing = Set(composers.compactMap { composer -> UUID? in
            if case .editing(let id) = composer.kind { return id }
            return nil
        })
        let cards = draft.comments.filter { $0.path == path && !editing.contains($0.id) }.map {
            LeoCommentItem(content: .card($0), side: $0.side, line: $0.line, isOutdated: $0.isOutdated)
        }
        let boxes = composers.filter { $0.path == path }.compactMap { composer -> LeoCommentItem? in
            // A box rewording a comment sits where the comment is now.
            if case .editing(let id) = composer.kind {
                guard let comment = draft.comments.first(where: { $0.id == id }) else { return nil }
                return LeoCommentItem(content: .composer(composer), side: comment.side, line: comment.line, isOutdated: comment.isOutdated)
            }
            return LeoCommentItem(content: .composer(composer), side: composer.side, line: composer.line, isOutdated: composer.isOutdated)
        }
        let all = cards + boxes
        // Stable: boxes come after the cards on their line, in the order they were added.
        let placed = all.filter { !$0.isOutdated }.enumerated().sorted { lhs, rhs in
            (lhs.element.line, lhs.element.side == .new ? 1 : 0, lhs.offset) < (rhs.element.line, rhs.element.side == .new ? 1 : 0, rhs.offset)
        }.map(\.element)
        return LeoCommentItems(placed: placed, outdated: all.filter(\.isOutdated))
    }

    /// Re-finds each open box after the diffs changed, as comments are. A box on a file that left the
    /// set stays open (its line shows as outdated); one on a file whose diff isn't loaded is left alone.
    func reanchorComposers() {
        guard !composers.isEmpty else { return }
        let byPath = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let resolved = composers.map { composer -> LeoCommentComposer in
            guard composer.kind == .new else { return composer }
            let file = byPath[composer.path]
            if let file, file.state != .loaded { return composer }
            let probe = LeoReviewComment(
                id: composer.id, path: composer.path, side: composer.side, line: composer.line, lineText: composer.lineText,
                contextBefore: composer.contextBefore, contextAfter: composer.contextAfter, body: composer.text)
            let found = LeoReviewAnchor.resolve(probe, in: file?.diff)
            var out = composer
            out.line = found.line
            out.isOutdated = found.isOutdated
            return out
        }
        if resolved != composers { composers = resolved }
    }
}
