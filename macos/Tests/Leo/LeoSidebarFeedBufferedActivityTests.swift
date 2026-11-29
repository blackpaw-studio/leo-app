import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// While the list refresh keeps failing the feed stays recovering, so
/// `agentActivity` events are buffered without a flush ever draining them.
/// The buffer must stay bounded by the agent count, not the event count (B-480).
@Suite(.timeLimit(.minutes(1)))
struct LeoSidebarFeedBufferedActivityTests {
    @Test func activityBufferedWhileTheListKeepsFailingHoldsOneEventPerAgent() async throws {
        let harness = FailingListHarness()
        await harness.start()
        try await until { await harness.daemon.listCount >= 1 }

        // A gap starts a recovery; every list fetch from here on fails.
        await harness.daemon.failFromNowOn()
        await harness.send(.gap(expected: 2, received: 5))
        try await until { await harness.feed.recovering }
        try await until { await harness.daemon.listCount >= 2 }

        for seq in 10..<210 {
            await harness.send(.agentActivity(
                seq: seq, at: nil, agent: seq.isMultiple(of: 2) ? "alpha" : "beta",
                activity: seq.isMultiple(of: 3) ? .working : .idle, currentAction: nil
            ))
        }
        // Events are handled in order: once the marker agent is buffered, so is everything before it.
        await harness.send(.agentActivity(seq: 300, at: nil, agent: "marker", activity: .working, currentAction: nil))
        try await until { await harness.feed.bufferedActivity.count >= 3 }

        #expect(await harness.feed.recovering, "the list never succeeded")
        #expect(await harness.feed.bufferedActivity.count == 3, "one buffered event per agent (alpha, beta, marker), not per event")
        await harness.stop()
    }
}

private struct FailingListHarness {
    let daemon = FailingListDaemon()
    let feed: LeoSidebarFeed
    private let stream: AsyncStream<LeoObserveEvent>
    private let continuation: AsyncStream<LeoObserveEvent>.Continuation

    init() {
        let (stream, continuation) = AsyncStream<LeoObserveEvent>.makeStream()
        self.stream = stream
        self.continuation = continuation
        feed = LeoSidebarFeed(
            daemon: daemon,
            activity: .init(events: { stream }, fetchState: { [] }),
            // Nothing retries or flushes on its own: the sleeps never finish.
            sleep: { _ in try await Task.sleep(nanoseconds: .max) },
            now: { 0 },
            sink: { _ in }
        )
    }

    func start() async {
        await feed.start()
        await feed.setPolling(true)
    }

    func stop() async { await feed.stop() }
    func send(_ event: LeoObserveEvent) async { continuation.yield(event) }
}

private enum FailingListError: Error { case serverError }

private actor FailingListDaemon: LeoDaemonClient {
    private var failing = false
    private(set) var listCount = 0

    func failFromNowOn() { failing = true }

    func listAgents() async throws -> [LeoAgent] {
        listCount += 1
        if failing { throw FailingListError.serverError }
        return []
    }

    func spawn(_ request: LeoSpawnRequest) async throws -> LeoAgent { fatalError() }
    func start(_ name: String) async throws { fatalError() }
    func stop(_ name: String, wakeOnMessage: Bool?) async throws { fatalError() }
    func restart(_ name: String) async throws -> LeoAgent { fatalError() }
    func reset(_ name: String) async throws { fatalError() }
    func setTemplate(_ name: String, template: String) async throws { fatalError() }
    func rename(_ name: String, newName: String) async throws -> LeoAgent { fatalError() }
    func delete(_ name: String, force: Bool?, deleteBranch: Bool?) async throws { fatalError() }
    func deletePlan(_ name: String) async throws -> LeoDeletePlan { fatalError() }
    func logs(_ name: String, lines: Int?) async throws -> String { fatalError() }
}
