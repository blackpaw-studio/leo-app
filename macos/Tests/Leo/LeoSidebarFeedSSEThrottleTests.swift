import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// B-485: agent state/spawn/stop events coalesce into one list refetch per
/// 100 ms window, and after one the next waits out a cooldown (like B-469's
/// `/state` one), so a flapping fleet can't refetch the list continuously.
@Suite(.timeLimit(.minutes(1)))
struct LeoSidebarFeedSSEThrottleTests {
    private static let window: UInt64 = 100_000_000
    private static let cooldown: UInt64 = 1_000_000_000

    // MARK: scheduler

    @Test func aRefreshForEventsStartsACooldownThatDefersTheNextRefreshToItsEnd() {
        var scheduler = connectedScheduler()
        _ = scheduler.reduce(.sseEvent(stateChanged(1)))
        let due = scheduler.reduce(.sseRefreshDue)
        #expect(due.first == .refreshNow)
        #expect(due.count == 2, "the refresh also starts the cooldown")

        // Events during the cooldown schedule nothing; the cooldown's end serves them once.
        #expect(scheduler.reduce(.sseEvent(stateChanged(2))).isEmpty)
        #expect(scheduler.reduce(.sseEvent(stateChanged(3))).isEmpty)
        let ended = scheduler.reduce(.sseCooldownElapsed)
        #expect(ended.first == .refreshNow)
        #expect(ended.count == 2, "serving the deferred events starts the next cooldown")
    }

    @Test func aCooldownThatEndsWithNothingAskedLeavesTheNextEventOnTheShortWindow() {
        var scheduler = connectedScheduler()
        _ = scheduler.reduce(.sseEvent(stateChanged(1)))
        _ = scheduler.reduce(.sseRefreshDue)

        #expect(scheduler.reduce(.sseCooldownElapsed).isEmpty)
        #expect(scheduler.reduce(.sseEvent(stateChanged(2))) == [.scheduleSSERefresh(after: 0.1)])
    }

    @Test func reconnectingForgetsTheCooldown() {
        var scheduler = connectedScheduler()
        _ = scheduler.reduce(.sseEvent(stateChanged(1)))
        _ = scheduler.reduce(.sseRefreshDue)
        _ = scheduler.reduce(.sseEvent(.disconnected(reason: "EOF")))
        _ = scheduler.reduce(.sseEvent(.connected))

        #expect(scheduler.reduce(.sseEvent(stateChanged(2))) == [.scheduleSSERefresh(after: 0.1)])
    }

    // MARK: feed

    @Test func aFlappingFleetRefetchesTheListOncePerCooldown() async throws {
        let harness = ThrottleHarness()
        try await harness.start()

        // First burst: served after the short window.
        await harness.send(stateChanged(2))
        try await until { !harness.clock.pending(Self.window).isEmpty }
        harness.clock.fire(Self.window)
        try await harness.waitForLists(harness.baseline + 1)

        // More flapping inside the cooldown: the short window passes, no refetch.
        await harness.send(stateChanged(3))
        await harness.send(stateChanged(4))
        for _ in 0..<50 { await Task.yield() }
        harness.clock.fire(Self.window)
        for _ in 0..<50 { await Task.yield() }
        #expect(harness.daemon.listCount == harness.baseline + 1, "events inside the cooldown wait for it")

        // The cooldown ends: one refetch serves the whole burst.
        try await until { !harness.clock.pending(Self.cooldown).isEmpty }
        harness.clock.fire(Self.cooldown)
        try await harness.waitForLists(harness.baseline + 2)
        await harness.feed.stop()
    }

    // MARK: helpers

    private func connectedScheduler() -> LeoPollScheduler {
        var scheduler = LeoPollScheduler()
        _ = scheduler.reduce(.sidebarVisibleCountChanged(1))
        _ = scheduler.reduce(.sseEvent(.connected))
        return scheduler
    }
}

private func stateChanged(_ seq: Int) -> LeoObserveEvent {
    .agentStateChanged(seq: seq, at: nil, agent: "alpha", status: .running, restarts: nil, wakeOnMessage: nil)
}

private final class ThrottleHarness: @unchecked Sendable {
    let daemon = ThrottleDaemon()
    let clock = LeoFiringClock()
    let feed: LeoSidebarFeed
    private let continuation: AsyncStream<LeoObserveEvent>.Continuation
    private(set) var baseline = 0

    init() {
        let (events, continuation) = AsyncStream<LeoObserveEvent>.makeStream()
        self.continuation = continuation
        let clock = clock
        feed = LeoSidebarFeed(
            daemon: daemon,
            activity: .init(events: { events }, fetchState: { [] }),
            sleep: { try await clock.sleep($0) },
            now: { 0 },
            sink: { _ in }
        )
    }

    func send(_ event: LeoObserveEvent) async { continuation.yield(event) }

    /// Starts the feed, connects SSE and waits until recovery's list and `/state` baseline are done.
    func start() async throws {
        await feed.start()
        await feed.setPolling(true)
        try await waitForLists(1)
        await feed.activityTask?.value
        await send(.connected)
        await send(.hello(seq: 1, at: nil, version: nil, serverTime: nil))
        try await waitForLists(2)
        await feed.activityTask?.value
        try await until { await feed.refreshTask == nil }
        baseline = daemon.listCount
    }

    func waitForLists(_ count: Int) async throws {
        try await until("the list to be fetched \(count) times") { daemon.listCount >= count }
        try await until { await feed.refreshTask == nil }
    }
}

private final class ThrottleDaemon: LeoDaemonClient, @unchecked Sendable {
    private let lock = NSLock()
    private var lists = 0

    var listCount: Int { lock.withLock { lists } }

    func listAgents() async throws -> [LeoAgent] {
        lock.withLock { lists += 1 }
        return [LeoAgent(
            name: "alpha", template: nil, repo: nil, workspace: nil, branch: nil, canonicalPath: nil, status: .running,
            startedAt: "s1", restarts: nil, stoppedReason: nil, wakeOnMessage: nil, displayName: nil
        )]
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
