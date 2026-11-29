import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// B-469: the sink is handed a snapshot only when it differs from the last one
/// it was handed, so an idle-ish fleet doesn't make the list re-diff for nothing.
@Suite(.timeLimit(.minutes(1)))
struct LeoSidebarFeedEmitDedupeTests {
    @Test func aRefreshThatChangesNothingDoesNotReachTheSink() async throws {
        let harness = DedupeHarness()
        try await harness.start()

        let delivered = harness.sink.count
        try await harness.refresh()
        try await harness.refresh()

        #expect(harness.sink.count == delivered, "an unchanged snapshot is not sent again")
        await harness.feed.stop()
    }

    @Test func theFirstSnapshotAfterARestartIsDeliveredEvenIfItEqualsTheLastOne() async throws {
        let harness = DedupeHarness()
        try await harness.start()
        let before = try #require(harness.sink.last)
        let delivered = harness.sink.count

        await harness.feed.stop()
        await harness.feed.start()
        try await harness.refresh()

        #expect(harness.sink.last == before, "the restart changed nothing the rows show")
        #expect(harness.sink.count > delivered, "a restarted feed always sends its first snapshot")
        await harness.feed.stop()
    }
}

private struct DedupeHarness {
    let daemon = DedupeDaemon()
    let sink = DedupeSink()
    let feed: LeoSidebarFeed

    init() {
        let daemon = daemon
        let sink = sink
        let (events, _) = AsyncStream<LeoObserveEvent>.makeStream()
        feed = LeoSidebarFeed(
            daemon: daemon,
            activity: .init(events: { events }, fetchState: { [] }),
            sleep: { _ in try await Task.sleep(nanoseconds: UInt64.max / 2) },
            now: { 0 },
            sink: { snapshot in sink.receive(snapshot) }
        )
    }

    /// Starts the feed and waits until it is steady: its first list and `/state` baseline have
    /// landed, and a second list has marked the rows as refreshed (the baseline's own snapshot
    /// hasn't), so nothing is left to change.
    func start() async throws {
        await feed.start()
        await feed.setPolling(true)
        try await refresh()
        await feed.activityTask?.value
        try await refresh()
    }

    /// Requests one more list refresh and waits for it, and its emission, to finish.
    func refresh() async throws {
        let target = daemon.listCount + 1
        await feed.refresh()
        try await until("the refresh to finish") {
            guard daemon.listCount >= target else { return false }
            return await feed.refreshTask == nil
        }
        await feed.drainEmissions()
    }
}

private final class DedupeSink: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshots: [LeoSidebarSnapshot] = []

    var count: Int { lock.withLock { snapshots.count } }
    var last: LeoSidebarSnapshot? { lock.withLock { snapshots.last } }

    func receive(_ snapshot: LeoSidebarSnapshot) { lock.withLock { snapshots.append(snapshot) } }
}

private final class DedupeDaemon: LeoDaemonClient, @unchecked Sendable {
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
