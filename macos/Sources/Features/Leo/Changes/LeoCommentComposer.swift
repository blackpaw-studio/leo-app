import Foundation
import LeoKit

/// A comment box open on a line: the reviewer is typing a new comment, or rewording a pending one.
/// It is a view of a comment in the shared review (`init(box:)`), which carries its own copy of the
/// line it is on, so the box survives a refresh that no longer shows the line (an agent deleting
/// the file) and the comment still says what it was about.
struct LeoCommentComposer: Identifiable, Equatable {
    enum Kind: Equatable {
        case new
        /// Rewording the pending comment with this id.
        case editing(UUID)
    }

    let id: UUID
    let kind: Kind
    var path: String
    var side: LeoReviewComment.Side
    /// 1-based, as the diff numbers it.
    var line: Int
    var text: String
    var lineText: String
    var contextBefore: [String]
    var contextAfter: [String]
    /// The line can no longer be found in the diff.
    var isOutdated = false

    /// Whether there is anything to add: a box with only whitespace is not a draft.
    var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

extension LeoCommentComposer {
    /// The box a review comment is: a draft with its words, or a pending comment being reworded with
    /// the reword so far. Nil for a comment that has no box open. The box's id is the comment's.
    init?(box comment: LeoReviewComment) {
        let kind: Kind
        let text: String
        switch (comment.state, comment.pendingBody) {
        case (.draft, _):
            (kind, text) = (.new, comment.body)
        case (.pending, let words?):
            (kind, text) = (.editing(comment.id), words)
        case (.pending, nil):
            return nil
        }
        self.init(
            id: comment.id, kind: kind, path: comment.path, side: comment.side, line: comment.line, text: text, lineText: comment.lineText,
            contextBefore: comment.contextBefore, contextAfter: comment.contextAfter, isOutdated: comment.isOutdated)
    }
}

/// One thing the diff shows for a comment: a pending card, or an open box.
struct LeoCommentItem: Identifiable, Equatable {
    enum Content: Equatable {
        case card(LeoReviewComment)
        case composer(LeoCommentComposer)
    }

    let content: Content
    let side: LeoReviewComment.Side
    /// 1-based.
    let line: Int
    let isOutdated: Bool

    /// The same thing listed with the outdated ones, for a line the view has no row for.
    var outdated: LeoCommentItem {
        LeoCommentItem(content: content, side: side, line: line, isOutdated: true)
    }

    var id: UUID {
        switch content {
        case .card(let comment): comment.id
        case .composer(let composer): composer.id
        }
    }
}

/// What one file shows for its comments: the ones that sit below their lines, and the ones whose
/// line is gone, which are listed together at the top of the file.
struct LeoCommentItems: Equatable {
    var placed: [LeoCommentItem] = []
    var outdated: [LeoCommentItem] = []

    var isEmpty: Bool { placed.isEmpty && outdated.isEmpty }
}

extension LeoCommentItems {
    /// Items in the order a file shows them: by line, the old side's before the new side's, then as given.
    /// The ones whose line is gone are listed apart.
    static func arranged(_ all: [LeoCommentItem]) -> LeoCommentItems {
        let placed = all.filter { !$0.isOutdated }.enumerated().sorted { lhs, rhs in
            (lhs.element.line, lhs.element.side == .new ? 1 : 0, lhs.offset) < (rhs.element.line, rhs.element.side == .new ? 1 : 0, rhs.offset)
        }.map(\.element)
        return LeoCommentItems(placed: placed, outdated: all.filter(\.isOutdated))
    }

    /// Each item found again in `diff`, the diff as the view shows it (hunks worked out from the buffer,
    /// which has unsaved edits git's numbering doesn't), so a box follows its line when the reviewer
    /// types above it. What the comment quotes (its stored anchor) is unchanged. Comments the review already
    /// lost on disk stay lost; nil diff: as they are.
    func resolved(in diff: LeoFileDiff?) -> LeoCommentItems {
        guard let diff else { return self }
        return Self.arranged(placed.map { item in
            switch item.content {
            case .card(var comment):
                let found = LeoReviewAnchor.resolve(comment, in: diff)
                comment.line = found.line
                comment.isOutdated = found.isOutdated
                return LeoCommentItem(content: .card(comment), side: item.side, line: found.line, isOutdated: found.isOutdated)
            case .composer(var composer):
                let probe = LeoReviewComment(
                    id: composer.id, path: composer.path, side: composer.side, line: composer.line, lineText: composer.lineText,
                    contextBefore: composer.contextBefore, contextAfter: composer.contextAfter, body: "")
                let found = LeoReviewAnchor.resolve(probe, in: diff)
                composer.line = found.line
                composer.isOutdated = found.isOutdated
                return LeoCommentItem(content: .composer(composer), side: item.side, line: found.line, isOutdated: found.isOutdated)
            }
        } + outdated)
    }
}
