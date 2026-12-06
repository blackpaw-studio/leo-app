import Foundation
import LeoKit

/// A comment box open on a line: the reviewer is typing a new comment, or rewording a pending one.
/// It carries its own copy of the line it is on, so the box survives a refresh that no longer
/// shows the line (an agent deleting the file) and the comment still says what it was about.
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
