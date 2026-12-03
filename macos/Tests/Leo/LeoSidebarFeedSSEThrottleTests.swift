import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// B-485: agent state/spawn/stop events coalesce into one list refetch per
/// 100 ms window, and after one the next waits out a cooldown (like B-469's
/// `/state` one), so a flapping fleet can't refetch the list continuously.
@Suite(.timeLimit(.minutes(1)))
struct LeoSidebarFeedSSEThrottleTests {
    private static let window = ThrottleHarness.window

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
        try await harness.firstBurst()

        // More flapping inside the cooldown: taken in, but no window and no refetch.
        try await harness.flap(from: 3)
        #expect(harness.clock.pending(Self.window).isEmpty, "an event inside the cooldown schedules no window")
        #expect(harness.daemon.listCount == harness.baseline + 1, "events inside the cooldown wait for it")

        // The cooldown ends: one refetch serves the whole burst.
        try await harness.endCooldowns()
        #expect(harness.daemon.listCount == harness.baseline + 2, "one refetch for everything the cooldown held")
        #expect(harness.clock.pending(Self.window).isEmpty)
        await harness.feed.stop()
    }

    /// The `/state` baseline is a recovery fetch: flapping only ever reaches
    /// `/state` through B-469's cooled metadata snapshot.
    @Test func aFlappingFleetNeverRefetchesTheStateBaseline() async throws {
        let harness = ThrottleHarness()
        try await harness.start()
        let statesBefore = harness.daemon.stateCount

        try await harness.firstBurst()
        #expect(await harness.feed.needsState == false)
        try await harness.flap(from: 3)
        #expect(await harness.feed.needsState == false, "a state event never asks for a baseline")
        try await harness.endCooldowns()
        #expect(await harness.feed.needsState == false)

        // The first burst's immediate snapshot, then at most one per fired cooldown.
        #expect(harness.daemon.stateCount - statesBefore <= 2)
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
    /// The coalescing window, and the cooldown the list and metadata fetches share.
    static let window: UInt64 = 100_000_000
    static let cooldown: UInt64 = 1_000_000_000

    let daemon = ThrottleDaemon()
    let clock = LeoFiringClock()
    let feed: LeoSidebarFeed
    private let continuation: AsyncStream<LeoObserveEvent>.Continuation
    private(set) var baseline = 0

    init() {
        let (events, continuation) = AsyncStream<LeoObserveEvent>.makeStream()
        self.continuation = continuation
        let clock = clock
        let daemon = daemon
        feed = LeoSidebarFeed(
            daemon: daemon,
            activity: .init(events: { events }, fetchState: { daemon.observedState() }),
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

    /// One state event, served after the short window: starts both 1 s
    /// cooldowns (the list's and B-469's metadata one).
    func firstBurst() async throws {
        await send(stateChanged(2))
        try await until("the coalescing window") { !clock.pending(Self.window).isEmpty }
        clock.fire(Self.window)
        try await waitForLists(baseline + 1)
    }

    /// Sends state and stop events, and waits until the feed has taken them
    /// all in: the stop, sent last, bumps its task-event count.
    func flap(from seq: Int) async throws {
        let mark = await feed.taskEventCount
        await send(stateChanged(seq))
        await send(stateChanged(seq + 1))
        await send(.agentStopped(seq: seq + 2, at: nil, agent: "beta", wakeOnMessage: nil))
        try await until("the feed to take in the burst") { await feed.taskEventCount > mark }
    }

    /// Ends the list and metadata cooldowns together (both sleep 1 s), then
    /// waits until what they held has run and both are armed again.
    func endCooldowns() async throws {
        try await until("both cooldowns to be armed") { clock.pending(Self.cooldown).count == 2 }
        clock.fire(Self.cooldown)
        try await waitForLists(baseline + 2)
        try await until("the trailing snapshot") { await feed.metadataInFlight == nil }
        try await until("both cooldowns to be armed again") { clock.pending(Self.cooldown).count == 2 }
    }
}

private final class ThrottleDaemon: LeoDaemonClient, @unchecked Sendable {
    private let lock = NSLock()
    private var lists = 0
    private var states = 0

    var listCount: Int { lock.withLock { lists } }
    /// `/state` fetches: recovery baselines and metadata snapshots alike.
    var stateCount: Int { lock.withLock { states } }

    func observedState() -> [LeoObservedAgent] {
        lock.withLock { states += 1 }
        return []
    }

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
