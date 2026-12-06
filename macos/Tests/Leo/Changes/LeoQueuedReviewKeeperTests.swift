import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A queued review is delivered with no window open, once, and never again after a relaunch.
@MainActor
struct LeoQueuedReviewKeeperTests {
    private static let host = "remote:studio"
    private static let agent = "alfred"

    @MainActor final class Env {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-queued-\(UUID().uuidString)", isDirectory: true)
        var drafts: LeoReviewDraftStore { LeoReviewDraftStore(directory: directory) }
        let connection = CurrentValueSubject<Bool, Never>(false)
        let gate = LeoDiffGate()
        var gated = false
        private(set) var sent: [String] = []
        private(set) var made = 0
        /// Results the next sends return; empty means delivered.
        var results: [LeoAgentSendResult] = []
        var target: LeoAgentTarget { LeoAgentTarget(machineID: LeoQueuedReviewKeeperTests.host, machineName: "studio", agent: LeoQueuedReviewKeeperTests.agent) }

        deinit { try? FileManager.default.removeItem(at: directory) }

        func queueOnDisk(note: String = "why?") throws {
            try drafts.save(LeoReviewDraft(comments: [], note: note, queued: true), host: LeoQueuedReviewKeeperTests.host, agent: LeoQueuedReviewKeeperTests.agent)
        }

        var onDisk: LeoReviewDraft? { try? drafts.load(host: LeoQueuedReviewKeeperTests.host, agent: LeoQueuedReviewKeeperTests.agent) }

        func makeSession() -> LeoReviewSession {
            made += 1
            return LeoReviewSession(
                hostKey: LeoQueuedReviewKeeperTests.host, agent: LeoQueuedReviewKeeperTests.agent, drafts: drafts,
                send: { [weak self] text in
                    let gate = await MainActor.run { () -> LeoDiffGate? in
                        self?.sent.append(text)
                        return self?.gated == true ? self?.gate : nil
                    }
                    await gate?.wait()
                    return await MainActor.run {
                        guard let self else { return .agentMissing(LeoAgentTarget(machineID: "x", machineName: "x", agent: "x")) }
                        return self.results.isEmpty ? .sent(self.target) : self.results.removeFirst()
                    }
                },
                connection: connection.eraseToAnyPublisher())
        }

        func makeKeeper(sessions: LeoReviewSessions? = nil) -> LeoQueuedReviewKeeper {
            LeoQueuedReviewKeeper(drafts: drafts, sessions: sessions ?? LeoReviewSessions()) { [self] _, _ in makeSession() }
        }
    }

    @Test func closingTheLastWindowMidSendStillDeliversOnceAndClearsTheDraft() async throws {
        let env = Env()
        try env.queueOnDisk()
        env.gated = true
        var session: LeoReviewSession? = env.makeSession()
        session?.attach()

        env.connection.send(true)
        await leoWaitUntil { env.sent.count == 1 }
        session?.detach()
        session = nil  // the window is gone; the send is still in flight
        await env.gate.open()
        await leoWaitUntil { env.onDisk?.isEmpty == true }

        #expect(env.sent.count == 1)
        #expect(env.onDisk == LeoReviewDraft(), "the sent review is gone from disk, and so is the queued flag")
    }

    @Test func aQueuedReviewWithNoWindowIsDeliveredOnceWhenItsMachineConnects() async throws {
        let env = Env()
        try env.queueOnDisk()
        let keeper = env.makeKeeper()
        keeper.restore()
        #expect(env.sent.isEmpty, "the machine is not connected yet")

        env.connection.send(true)
        await leoWaitUntil { env.onDisk?.isEmpty == true }
        env.connection.send(false)
        env.connection.send(true)
        await leoWaitUntil { keeper.heldCount == 0 }

        #expect(env.sent.count == 1)
        #expect(env.onDisk == LeoReviewDraft())
        #expect(keeper.heldCount == 0, "nothing queued and no window: the session is let go")
    }

    /// Relaunch with the machine already connected: a fresh keeper over the draft folder sends at once.
    @Test func aReviewQueuedBeforeRelaunchIsDeliveredAtOnceWhenTheMachineIsAlreadyConnected() async throws {
        let env = Env()
        try env.queueOnDisk()
        env.connection.send(true)
        let sessions = LeoReviewSessions()
        let keeper = env.makeKeeper(sessions: sessions)

        keeper.restore()
        await leoWaitUntil { env.onDisk?.isEmpty == true }

        #expect(env.sent.count == 1)
        #expect(env.onDisk == LeoReviewDraft())
        #expect(keeper.heldCount == 0)
    }

    /// Nothing but the keeper holds a restored session while it waits: the registry only keeps it weakly.
    @Test func aRestoredSessionStaysAliveWhileItsReviewIsQueued() async throws {
        let env = Env()
        try env.queueOnDisk()
        let sessions = LeoReviewSessions()
        let keeper = env.makeKeeper(sessions: sessions)

        keeper.restore()
        await Task.yield()

        #expect(keeper.heldCount == 1)
        #expect(sessions.session(hostKey: Self.host, agent: Self.agent, making: { nil }) != nil, "still the live session")
        env.connection.send(true)
        await leoWaitUntil { env.onDisk?.isEmpty == true }
        #expect(env.sent.count == 1)
    }

    @Test func aRelaunchNeverResendsADeliveredReview() async throws {
        let env = Env()
        try env.queueOnDisk()
        let first = env.makeKeeper()
        first.restore()
        env.connection.send(true)
        await leoWaitUntil { env.onDisk?.isEmpty == true }
        await leoWaitUntil { first.heldCount == 0 }
        #expect(env.sent.count == 1)

        let relaunched = env.makeKeeper()  // a fresh owner over the same draft folder
        relaunched.restore()
        env.connection.send(false)
        env.connection.send(true)
        await Task.yield()

        #expect(env.made == 1, "nothing queued on disk: no session is even made")
        #expect(env.sent.count == 1)
        #expect(relaunched.heldCount == 0)
    }

    @Test func aReviewQueuedInAWindowThatThenClosesStillGoesOutOnReconnect() async throws {
        let env = Env()
        let sessions = LeoReviewSessions()
        let keeper = env.makeKeeper(sessions: sessions)
        let session = sessions.session(hostKey: Self.host, agent: Self.agent) { env.makeSession() }
        session.attach()
        env.connection.send(true)
        env.results = [.unreachable(env.target, text: "t")]
        session.setNote("why?", context: nil)
        await session.sendReview(context: nil)  // the machine drops as it sends: queued
        #expect(session.sendStatus == .queued)
        #expect(keeper.heldCount == 1)
        env.connection.send(false)

        session.detach()  // the window closes
        env.connection.send(true)
        await leoWaitUntil { env.onDisk?.isEmpty == true }

        #expect(env.sent.count == 2, "the attempt that found the machine away, then the one delivery")
        #expect(env.onDisk == LeoReviewDraft())
    }
}
