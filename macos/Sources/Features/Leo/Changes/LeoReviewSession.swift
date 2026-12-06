import Combine
import Foundation
import LeoKit

/// One agent's review as the reviewer made it: the comments and note, the Viewed marks and the send
/// queue. Every window on that agent shares one, so a comment typed in one is in the other at once,
/// a write to disk is never a stale copy, and a queued review goes out once. What belongs to one
/// window's view of the diff (selection, scroll, expanded regions) stays in its `LeoChangesModel`.
@MainActor final class LeoReviewSession: ObservableObject {
    @Published private(set) var draft: LeoReviewDraft
    @Published private(set) var draftIssue: String?
    @Published private(set) var viewed = LeoViewedSet()
    private var sender: LeoReviewSender!
    private var senderChanges: AnyCancellable?

    let hostKey: String
    let agent: String
    private let drafts: LeoReviewDraftStore
    /// The windows using this session; the last one leaving stops it.
    private var holders = 0
    private(set) var isStopped = false

    private final class Owner { weak var session: LeoReviewSession? }

    /// - Parameters:
    ///   - send: delivers the review text to the agent.
    ///   - connection: whether the agent's machine is connected, as it changes; a queued review
    ///     restored from disk goes out when it is.
    init(
        hostKey: String, agent: String, drafts: LeoReviewDraftStore, send: @escaping @Sendable (String) async -> LeoAgentSendResult,
        connection: AnyPublisher<Bool, Never>
    ) {
        self.hostKey = hostKey
        self.agent = agent
        self.drafts = drafts
        var loaded = LeoReviewDraft()
        var issue: String?
        do {
            loaded = try drafts.load(host: hostKey, agent: agent)
        } catch {
            issue = LeoChangesModel.describe(draftError: error)
        }
        draft = loaded
        draftIssue = issue
        let owner = Owner()
        sender = LeoReviewSender(
            agent: agent, send: send,
            payload: { owner.session?.reviewPayload() },
            didSend: { comments, note in owner.session?.didSend(comments: comments, note: note) },
            queuedChanged: { owner.session?.setQueued($0) },
            connection: connection, isQueued: loaded.queued)
        owner.session = self
        senderChanges = sender.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    // MARK: Holders

    func attach() { holders += 1 }

    /// A window is done with the session; the last one ends its connection subscription.
    func detach() {
        holders = max(0, holders - 1)
        guard holders == 0, !isStopped else { return }
        isStopped = true
        sender.stop()
    }

    // MARK: Viewed

    func updateViewed(_ change: (inout LeoViewedSet) -> Void) {
        var updated = viewed
        change(&updated)
        if updated != viewed { viewed = updated }
    }

    // MARK: Comments

    func add(_ comment: LeoReviewComment, context: LeoReviewContext?) {
        draft.comments.append(comment)
        if let context { draft.context = context }
        save()
    }

    func editComment(_ id: UUID, body: String) {
        guard let index = draft.comments.firstIndex(where: { $0.id == id }) else { return }
        draft.comments[index].body = body
        save()
    }

    func removeComment(_ id: UUID) {
        draft.comments.removeAll { $0.id == id }
        save()
    }

    func setNote(_ note: String, context: LeoReviewContext?) {
        draft.note = note
        if draft.context == nil { draft.context = context }
        save()
    }

    /// The review bar's Discard, after its confirmation: comments, note and any queued send.
    func discard() {
        sender.cancelQueue()
        draft = LeoReviewDraft()
        save()
    }

    func replaceComments(_ comments: [LeoReviewComment]) {
        guard comments != draft.comments else { return }
        draft.comments = comments
        save()
    }

    /// The window the reviewer sent from says what the review is about.
    func setContext(_ context: LeoReviewContext) {
        guard draft.context != context else { return }
        draft.context = context
        save()
    }

    func dismissDraftIssue() { draftIssue = nil }

    // MARK: Sending

    var sendStatus: LeoReviewSender.Status { sender.status }
    var isSendEnabled: Bool { sender.isSendEnabled }

    /// Sends the review. `context` is what the window sending it knows the diff to be; without one
    /// (no diff loaded) the saved scope stays as it is.
    func sendReview(context: LeoReviewContext?) async {
        if let context { setContext(context) }
        await sender.sendReview()
    }

    /// Stops a queued review from going out, or one in flight from queueing. The drafts stay.
    func cancelQueue() { sender.cancelQueue() }

    func dismissSendNotice() { sender.dismissNotice() }

    /// What the sender formats. The scope is the one saved with the comments, so a review restored
    /// from disk (or sent from a window that has not loaded a diff) still says what it is about; a
    /// draft from before that was recorded says Uncommitted rather than name a base it can't vouch for.
    func reviewPayload() -> LeoReviewPayload? {
        guard !draft.isEmpty else { return nil }
        let context = draft.context ?? LeoReviewContext(scope: .uncommitted, base: nil)
        return LeoReviewPayload(comments: draft.comments, note: draft.note, scope: context.scope, base: context.base)
    }

    /// Clears what a delivered message held. A comment edited since it was sent stays, as it now
    /// reads, and so does a note changed meanwhile; moving to another line is not an edit.
    private func didSend(comments sent: [LeoReviewComment], note: String) {
        draft.comments.removeAll { current in sent.contains { $0.isSameWords(as: current) } }
        if draft.note == note { draft.note = "" }
        if draft.isEmpty { draft.context = nil }
        save()
    }

    private func setQueued(_ queued: Bool) {
        draft.queued = queued
        save()
    }

    private func save() {
        do {
            try drafts.save(draft, host: hostKey, agent: agent)
        } catch {
            draftIssue = LeoChangesModel.describe(draftError: error)
        }
    }
}

private extension LeoReviewComment {
    /// The same comment with the same words on the same code, wherever the diff has moved it.
    func isSameWords(as other: LeoReviewComment) -> Bool {
        id == other.id && body == other.body && path == other.path && side == other.side && lineText == other.lineText
    }
}
