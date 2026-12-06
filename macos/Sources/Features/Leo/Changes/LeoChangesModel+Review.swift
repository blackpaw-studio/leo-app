import Foundation
import LeoKit

/// Viewed marks, comments and drafts: the part of a review that is the reviewer's own work.
extension LeoChangesModel {
    // MARK: Viewed

    private func viewedContent(_ path: String) -> String? {
        files.first { $0.path == path }.flatMap { LeoViewedContent.id(for: $0, binarySize: binarySizes[$0.path]) }
    }

    func isViewed(_ path: String) -> Bool {
        viewedContent(path).map { viewed.contains(path: path, content: $0) } ?? false
    }

    /// Marks or unmarks a file as Viewed. A file whose diff isn't loaded has no content to mark.
    func toggleViewed(_ path: String) {
        guard let content = viewedContent(path) else { return }
        session.updateViewed { set in
            if set.contains(path: path, content: content) { set.unmark(path: path) } else { set.mark(path: path, content: content) }
        }
    }

    func pruneViewed() {
        let current = files.reduce(into: [String: String]()) { $0[$1.path] = viewedContent($1.path) }
        session.updateViewed { $0.prune(current: current) }
    }

    // MARK: Comments

    /// What the diff this window shows is: the scope as it really is, with a fallback applied. Nil
    /// until a diff has loaded, when this window knows nothing a saved scope should give way to.
    private var reviewContext: LeoReviewContext? {
        changeSet.map { LeoReviewContext(scope: effectiveScope, base: $0.base) }
    }

    /// A comment on one line of a loaded diff; nil when the diff doesn't show that line (a comment
    /// outside a hunk isn't allowed) or the body is empty.
    @discardableResult
    func addComment(path: String, side: LeoReviewComment.Side, line: Int, body: String) -> LeoReviewComment? {
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let file = files.first(where: { $0.path == path }), file.state == .loaded,
            let anchor = LeoReviewAnchor.snapshot(line: line, side: side, in: file.diff)
        else { return nil }
        let comment = LeoReviewComment(
            path: path, side: side, line: line, lineText: anchor.text, contextBefore: anchor.before, contextAfter: anchor.after, body: body)
        session.add(comment, context: reviewContext)
        return comment
    }

    func editComment(_ id: UUID, body: String) { session.editComment(id, body: body) }

    func removeComment(_ id: UUID) { session.removeComment(id) }

    func setNote(_ note: String) { session.setNote(note, context: reviewContext) }

    /// The review bar's Discard, after its confirmation: comments, note and any queued send.
    func discardDrafts() { session.discard() }

    func dismissDraftIssue() { session.dismissDraftIssue() }

    /// Re-finds each comment after the diffs changed. A file that left the set outdates its comments
    /// too; a file whose diff isn't loaded (large, failed, listed) is left alone until it is.
    func reanchorComments() {
        let byPath = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        session.replaceComments(
            draft.comments.map { comment -> LeoReviewComment in
                guard let file = byPath[comment.path] else { return LeoReviewAnchor.resolve(comment, in: nil) }
                return file.state == .loaded ? LeoReviewAnchor.resolve(comment, in: file.diff) : comment
            })
    }

    // MARK: Sending

    /// Sends the review, naming the scope this window's diff has. (A review queued by an earlier run
    /// goes out with the scope it was saved with.)
    func sendReview() async {
        await session.sendReview(context: reviewContext)
    }
}
