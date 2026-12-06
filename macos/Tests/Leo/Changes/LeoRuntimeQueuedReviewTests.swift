import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A queued review reaches its agent through the real runtime wiring: the daemon the review goes
/// through, not the machine's git, decides when it is sent. This Mac is "reachable" for git
/// whatever its daemon does, but a review needs the daemon.
@MainActor
struct LeoRuntimeQueuedReviewTests {
    private struct Env {
        let runtime: LeoRuntime
        let chat: FakeChatClient
        let drafts: LeoReviewDraftStore
    }

    private func env(queued: Bool) throws -> Env {
        let chat = FakeChatClient()
        let activitySource = LeoSidebarActivitySource(events: { AsyncStream { $0.finish() } }, fetchState: { [] })
        let runtime = LeoRuntime(
            daemon: RuntimeTestDaemon(), cli: .recordingForTests(), activitySource: activitySource, defaults: LeoInMemoryDefaults(),
            templateFetchRunner: LeoRecordingTemplateRunner(), machineRunner: LeoRecordingTemplateRunner(), chatClient: chat)
        let drafts = LeoReviewDraftStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("leo-queued-rt-\(UUID().uuidString)", isDirectory: true))
        runtime.reviewDrafts = drafts
        if queued { try drafts.save(LeoReviewDraft(comments: [], note: "check the retry path", queued: true), host: "local", agent: "alfred") }
        return Env(runtime: runtime, chat: chat, drafts: drafts)
    }

    private func connect(_ runtime: LeoRuntime) {
        runtime.applyConnection(host: .local, generation: runtime.machines.generation(for: .local), state: .connected(socketPath: "/leo.sock"))
    }

    private func disconnect(_ runtime: LeoRuntime) {
        runtime.applyConnection(host: .local, generation: runtime.machines.generation(for: .local), state: .connecting)
    }

    private func settle(_ runtime: LeoRuntime) async {
        // The connection binds its clients on a task of its own.
        await awaitCondition(message: "This Mac's chat client never bound") { await MainActor.run { runtime.chat.client(for: .local) != nil } }
    }

    // MARK: A local review waits for the daemon, not for git

    @Test func aLocalReviewQueuedWhileTheDaemonIsDownIsDeliveredOnceWhenItComesBack() async throws {
        let env = try env(queued: false)
        defer { env.runtime.shutdown() }
        var gitReachable: [Bool] = []
        let git = LeoRuntime.reachabilityFeed(env.runtime.machines.connectionStates, host: .local).sink { gitReachable.append($0) }
        defer { git.cancel() }
        connect(env.runtime)
        await settle(env.runtime)
        disconnect(env.runtime)
        let session = env.runtime.reviewSession(for: .local, agent: "alfred")
        session.attach()
        session.setNote("check the retry path", context: nil)

        await session.sendReview(context: nil)
        #expect(session.sendStatus == .queued, "the daemon is down: the review waits")
        #expect(await env.chat.sent.isEmpty)

        connect(env.runtime)
        await awaitCondition(message: "the queued review was never delivered") { await env.chat.sent.count == 1 }
        await awaitCondition(message: "the draft was never cleared") { (try? env.drafts.load(host: "local", agent: "alfred"))?.isEmpty == true }

        #expect(await env.chat.sent.count == 1, "exactly once")
        #expect(gitReachable.allSatisfy { $0 }, "git and edits stayed enabled through the drop")
    }

    @Test func thisMacIsReachableForGitWhateverItsDaemonDoes() {
        let states = CurrentValueSubject<[LeoHostID: LeoHostConnectionState], Never>([:])
        var seen: [Bool] = []
        let subscription = LeoRuntime.reachabilityFeed(states.eraseToAnyPublisher(), host: .local).sink { seen.append($0) }
        defer { subscription.cancel() }

        states.send([.local: .connected(socketPath: "/leo.sock")])
        states.send([.local: .failed(message: "gone", hint: nil)])

        #expect(seen.allSatisfy { $0 })
    }

    @Test func theDaemonFeedFollowsTheDaemonForThisMacToo() {
        let ready = CurrentValueSubject<Set<LeoHostID>, Never>([])
        var seen: [Bool] = []
        let subscription = LeoRuntime.daemonDeliveryFeed(ready.eraseToAnyPublisher(), host: .local).sink { seen.append($0) }
        defer { subscription.cancel() }

        ready.send([.local])
        ready.send([.local, .remote("box")])  // another machine says nothing about this one
        ready.send([.remote("box")])
        ready.send([.local, .remote("box")])

        #expect(seen == [false, true, false, true])
    }

    // MARK: Relaunch

    /// The queued review is restored before the daemon has connected (restore runs in `start()`,
    /// the connection finishes later): it goes out when the daemon comes up, with nothing but the
    /// app-level keeper holding it.
    @Test func aReviewQueuedBeforeRelaunchIsDeliveredOnceWhenTheDaemonComesUpAfterLaunch() async throws {
        let env = try env(queued: true)
        defer { env.runtime.shutdown() }

        env.runtime.queuedReviews.restore()
        // Whatever the restored session tried at launch is over before the daemon comes up.
        await env.runtime.reviewSession(for: .local, agent: "alfred").settle()
        #expect(await env.chat.sent.isEmpty, "no daemon yet")

        connect(env.runtime)
        await awaitCondition(message: "the restored review was never delivered") { await env.chat.sent.count == 1 }
        await awaitCondition(message: "the draft was never cleared") { (try? env.drafts.load(host: "local", agent: "alfred"))?.isEmpty == true }
        disconnect(env.runtime)
        connect(env.runtime)
        await settle(env.runtime)

        #expect(await env.chat.sent.count == 1, "never re-sent")
        #expect(env.runtime.queuedReviews.heldCount == 0, "delivered: the keeper lets it go")
    }

    @Test func aReviewQueuedBeforeRelaunchIsDeliveredAtOnceWhenTheDaemonIsAlreadyUp() async throws {
        let env = try env(queued: true)
        defer { env.runtime.shutdown() }
        connect(env.runtime)
        await settle(env.runtime)

        env.runtime.queuedReviews.restore()

        await awaitCondition(message: "the restored review was never delivered") { await env.chat.sent.count == 1 }
        #expect(await env.chat.sent.count == 1)
    }
}
