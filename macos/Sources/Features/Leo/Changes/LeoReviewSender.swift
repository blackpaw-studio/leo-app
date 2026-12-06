import Combine
import Foundation
import LeoKit
import os

/// What a review says, as the model holds it at the moment of sending.
struct LeoReviewPayload: Equatable, Sendable {
    var comments: [LeoReviewComment]
    var note: String
    /// The scope the diff was really in: a fallback to Uncommitted is already applied.
    var scope: LeoDiffScope
    var base: String?

    /// Whether there is anything to say: a comment, or a note with words in it.
    var hasContent: Bool { !comments.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// Sends a review to its agent and keeps it from being lost: a machine that is away queues it, and
/// it goes out by itself the next time the machine connects.
@MainActor final class LeoReviewSender: ObservableObject {
    enum Status: Equatable {
        case idle
        case sending
        /// Waiting for the machine; sent on its next connect unless cancelled.
        case queued
        /// "Sent to <agent>", until dismissed.
        case sent(agent: String)
        /// "<agent> isn't available"; the drafts stay.
        case agentMissing(agent: String)
        /// The comments alone exceed the message limit: "Review too long, send in parts".
        case tooLong
    }

    @Published private(set) var status: Status

    private let agent: String
    private let send: @Sendable (String) async -> LeoAgentSendResult
    private let payload: @MainActor () -> LeoReviewPayload?
    private let didSend: @MainActor ([LeoReviewComment], String) -> Void
    private let queuedChanged: @MainActor (Bool) -> Void
    /// What must stay alive while an attempt runs (the session the hooks above reach through a weak
    /// reference): taken when an attempt begins, dropped when it ends.
    private let retainer: @Sendable () -> AnyObject?
    private var subscription: AnyCancellable?
    /// Connections seen (counted as they arrive) and handled (counted when their send attempt ends),
    /// so a test can wait for every attempt to finish and then say what did or didn't happen.
    private let connectionsSeen = OSAllocatedUnfairLock(initialState: 0)
    private(set) var connectionsHandled = 0
    /// Cancel was pressed while a send was in flight: an unreachable result must not queue.
    private var cancelRequested = false

    /// - Parameters:
    ///   - retainer: the object the hooks report to, kept alive for the length of every attempt.
    ///   - payload: the review as it is now; nil when there is nothing to send.
    ///   - didSend: called after a send landed, with the comments and note that message held, so the
    ///     model clears only what is still exactly that and keeps anything typed or edited meanwhile.
    ///   - queuedChanged: the queue was set or cleared; the model saves it with the drafts.
    ///   - connection: whether the agent's machine is connected, as it changes. The first value is
    ///     the state now; a queued review restored from disk goes out at once if that is `true`.
    init(
        agent: String,
        send: @escaping @Sendable (String) async -> LeoAgentSendResult,
        payload: @escaping @MainActor () -> LeoReviewPayload?,
        didSend: @escaping @MainActor (_ comments: [LeoReviewComment], _ note: String) -> Void,
        queuedChanged: @escaping @MainActor (Bool) -> Void,
        connection: AnyPublisher<Bool, Never>,
        isQueued: Bool,
        retainer: @escaping @Sendable () -> AnyObject? = { nil }
    ) {
        self.agent = agent
        self.send = send
        self.payload = payload
        self.didSend = didSend
        self.queuedChanged = queuedChanged
        self.retainer = retainer
        status = isQueued ? .queued : .idle
        subscription = connection.removeDuplicates().sink { [weak self] isConnected in
            guard isConnected, let self else { return }
            connectionsSeen.withLock { $0 += 1 }
            // Held from here, not from the hop below: the last window closing in between must not
            // end the session the send reports to.
            let held = retainer()
            Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    connectionsHandled += 1
                    withExtendedLifetime(held) {}
                }
                guard status == .queued else { return }
                await submit()
            }
        }
    }

    /// Whether Send can be pressed: there is something to say and it fits in one message.
    var isSendEnabled: Bool {
        guard status != .sending, let payload = payload() else { return false }
        return Self.message(for: payload) != .tooLong && payload.hasContent
    }

    func sendReview() async { await submit() }

    /// Stops a queued review from going out, or one in flight from queueing if the machine turns out
    /// to be away. The drafts stay.
    func cancelQueue() {
        switch status {
        case .queued:
            status = .idle
            queuedChanged(false)
        case .sending:
            cancelRequested = true
        case .idle, .sent, .agentMissing, .tooLong:
            break
        }
    }

    func dismissNotice() {
        switch status {
        case .sent, .agentMissing, .tooLong: status = .idle
        case .idle, .sending, .queued: break
        }
    }

    /// Waits until every connection that has arrived was acted on or ignored.
    func settle() async {
        while connectionsHandled < connectionsSeen.withLock({ $0 }) { await Task.yield() }
    }

    /// Ends the connection subscription (the model is going away).
    func stop() { subscription = nil }

    private static func message(for payload: LeoReviewPayload) -> LeoReviewMessageResult {
        LeoReviewMessage.format(comments: payload.comments, note: payload.note, scope: payload.scope, base: payload.base, agent: "")
    }

    private func submit() async {
        guard status != .sending else { return }
        // The review's hooks reach the session weakly; it stays until the send is recorded.
        let held = retainer()
        defer { withExtendedLifetime(held) {} }
        guard let payload = payload(), payload.hasContent else {
            // Discard emptied the drafts while the review waited: there is nothing left to queue.
            if status == .queued {
                status = .idle
                queuedChanged(false)
            }
            return
        }
        guard case .ok(let text) = Self.message(for: payload) else {
            // Too long to ever go out as one message: shown as such, not left queued (and held at every launch).
            if status == .queued { queuedChanged(false) }
            status = .tooLong
            return
        }
        let wasQueued = status == .queued
        status = .sending
        cancelRequested = false
        let result = await send(text)
        let cancelled = cancelRequested
        cancelRequested = false
        switch result {
        case .sent:
            status = .sent(agent: agent)
            if wasQueued { queuedChanged(false) }
            didSend(payload.comments, payload.note)
        case .unreachable, .unauthorized:
            if cancelled {
                status = .idle
                if wasQueued { queuedChanged(false) }
            } else {
                status = .queued
                if !wasQueued { queuedChanged(true) }
            }
        case .agentMissing:
            status = .agentMissing(agent: agent)
            if wasQueued { queuedChanged(false) }
        }
    }
}
