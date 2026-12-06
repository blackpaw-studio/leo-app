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
        var updated = viewed
        if updated.contains(path: path, content: content) { updated.unmark(path: path) } else { updated.mark(path: path, content: content) }
        viewed = updated
    }

    func pruneViewed() {
        var updated = viewed
        let current = files.reduce(into: [String: String]()) { $0[$1.path] = viewedContent($1.path) }
        updated.prune(current: current)
        if updated != viewed { viewed = updated }
    }

    // MARK: Comments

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
        draft.comments.append(comment)
        saveDraft()
        return comment
    }

    func editComment(_ id: UUID, body: String) {
        guard let index = draft.comments.firstIndex(where: { $0.id == id }) else { return }
        draft.comments[index].body = body
        saveDraft()
    }

    func removeComment(_ id: UUID) {
        draft.comments.removeAll { $0.id == id }
        saveDraft()
    }

    func setNote(_ note: String) {
        draft.note = note
        saveDraft()
    }

    /// The review bar's Discard, after its confirmation: comments, note and any queued send.
    func discardDrafts() {
        sender.cancelQueue()
        draft = LeoReviewDraft()
        saveDraft()
    }

    func dismissDraftIssue() { draftIssue = nil }

    /// Re-finds each comment after the diffs changed. A file that left the set outdates its comments
    /// too; a file whose diff isn't loaded (large, failed, listed) is left alone until it is.
    func reanchorComments() {
        let byPath = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let resolved = draft.comments.map { comment -> LeoReviewComment in
            guard let file = byPath[comment.path] else { return LeoReviewAnchor.resolve(comment, in: nil) }
            return file.state == .loaded ? LeoReviewAnchor.resolve(comment, in: file.diff) : comment
        }
        guard resolved != draft.comments else { return }
        draft.comments = resolved
        saveDraft()
    }

    // MARK: Sending

    /// What the sender formats: the drafts, in the scope the diff really had.
    func reviewPayload() -> LeoReviewPayload? {
        guard !draft.isEmpty else { return nil }
        return LeoReviewPayload(comments: draft.comments, note: draft.note, scope: effectiveScope, base: changeSet?.base)
    }

    /// Clears what a delivered message held. A comment edited since it was sent stays, as it now
    /// reads, and so does a note changed meanwhile; moving to another line is not an edit.
    func didSend(comments sent: [LeoReviewComment], note: String) {
        draft.comments.removeAll { current in sent.contains { $0.isSameWords(as: current) } }
        if draft.note == note { draft.note = "" }
        saveDraft()
    }

    func setQueued(_ queued: Bool) {
        draft.queued = queued
        saveDraft()
    }

    private func saveDraft() {
        do {
            try dependencies.drafts.save(draft, host: dependencies.hostKey, agent: dependencies.agent)
        } catch {
            draftIssue = Self.describe(draftError: error)
        }
    }
}

private extension LeoReviewComment {
    /// The same comment with the same words on the same code, wherever the diff has moved it.
    func isSameWords(as other: LeoReviewComment) -> Bool {
        id == other.id && body == other.body && path == other.path && side == other.side && lineText == other.lineText
    }
}
