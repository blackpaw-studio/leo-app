import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A machine's section layout through the feed: fetched after hello (only
/// when the daemon advertises `sidebar_layout`), replaced by a
/// `sidebar_layout_changed` event only when its rev is higher, refetched on a
/// gap, and reported as unsupported (nil) when the daemon has no layout.
@Suite(.timeLimit(.minutes(1)))
struct LeoSidebarFeedSectionLayoutTests {
    private static let section = LeoAgentSection(id: "s1", name: "Pinned", density: .rows, agents: ["alpha"])

    private static func layout(_ rev: Int, name: String = "Pinned") -> LeoSectionLayout {
        LeoSectionLayout(rev: rev, sections: [LeoAgentSection(id: "s1", name: name, density: .rows, agents: ["alpha"])])
    }

    private static func hello(_ features: [String] = ["sidebar_layout"]) -> LeoObserveEvent {
        .hello(seq: 1, at: nil, version: "1", serverTime: nil, bootID: "boot-a", features: features)
    }

    private func started(_ harness: LayoutHarness, features: [String] = ["sidebar_layout"]) async throws {
        await harness.start()
        await harness.activity.send(Self.hello(features))
        try await harness.pump { $0.rows.first?.startedAt == "t1" }
        await harness.settle()
    }

    @Test func helloFetchesTheLayoutWhenAdvertised() async throws {
        let harness = LayoutHarness(served: Self.layout(3))
        try await started(harness)
        #expect(await harness.delivered.last == .some(Self.layout(3)))
        await harness.stop()
    }

    @Test func noFetchWithoutTheFeature() async throws {
        let harness = LayoutHarness(served: Self.layout(3))
        try await started(harness, features: [])
        #expect(await harness.daemon.fetchCount == 0)
        #expect(await harness.delivered.isEmpty)
        await harness.stop()
    }

    @Test func layoutEventWithHigherRevReplacesLayout() async throws {
        let harness = LayoutHarness(served: Self.layout(3))
        try await started(harness)
        await harness.activity.send(.sidebarLayoutChanged(seq: 2, layout: Self.layout(4, name: "Renamed")))
        try await harness.waitForDelivery { $0 == Self.layout(4, name: "Renamed") }
        await harness.stop()
    }

    @Test func olderOrEqualRevEventIsIgnored() async throws {
        let harness = LayoutHarness(served: Self.layout(5))
        try await started(harness)
        let before = await harness.delivered.count
        await harness.activity.send(.sidebarLayoutChanged(seq: 2, layout: Self.layout(5, name: "Same")))
        await harness.activity.send(.sidebarLayoutChanged(seq: 3, layout: Self.layout(4, name: "Older")))
        await harness.settle()
        #expect(await harness.delivered.count == before)
        await harness.stop()
    }

    @Test func gapRefetchesTheLayout() async throws {
        let harness = LayoutHarness(served: Self.layout(3))
        try await started(harness)
        await harness.daemon.serve(Self.layout(6, name: "After gap"))
        await harness.activity.send(.gap(expected: 2, received: 9))
        try await harness.waitForDelivery { $0 == Self.layout(6, name: "After gap") }
        await harness.stop()
    }

    @Test func aReconnectHelloWithoutTheFeatureDeliversNil() async throws {
        let harness = LayoutHarness(served: Self.layout(3))
        try await started(harness)
        #expect(await harness.delivered.last == .some(Self.layout(3)))
        await harness.activity.send(Self.hello([]))
        try await harness.waitForDelivery { $0 == nil }
        #expect(await harness.delivered.last == .some(nil))
        await harness.stop()
    }

    @Test func unsupportedDaemonDeliversNil() async throws {
        let harness = LayoutHarness(served: nil)
        try await started(harness)
        #expect(await harness.delivered.count == 1)
        #expect(await harness.delivered.last == .some(nil))
        await harness.stop()
    }
}

private struct LayoutHarness {
    let clock = TurnClock()
    let activity = TurnActivity(usage: nil)
    let daemon: LayoutDaemon
    let recorder = TurnRecorder()
    let layouts = LayoutRecorder()
    let feed: LeoSidebarFeed

    init(served: LeoSectionLayout?) {
        daemon = LayoutDaemon(served: served)
        let (daemon, activity, clock, recorder, layouts) = (daemon, activity, clock, recorder, layouts)
        feed = LeoSidebarFeed(
            daemon: daemon,
            activity: .init(events: { await activity.events() }, observedState: { await activity.fetchState() }),
            sleep: { try await clock.sleep($0) },
            now: { 0 },
            onSectionLayout: { _, layout in layouts.append(layout) },
            sink: { snapshot in Task { await recorder.append(snapshot) } }
        )
    }

    var delivered: [LeoSectionLayout?] { get async { await layouts.values } }

    func start() async {
        await feed.start()
        await feed.setPolling(true)
    }

    func stop() async { await feed.stop() }

    func pump(_ condition: @escaping @Sendable (LeoSidebarSnapshot) -> Bool) async throws {
        try await until {
            if let last = await recorder.last, condition(last) { return true }
            await clock.advanceAll()
            return false
        }
    }

    func waitForDelivery(_ condition: @escaping @Sendable (LeoSectionLayout?) -> Bool) async throws {
        try await until {
            if await layouts.values.contains(where: condition) { return true }
            await clock.advanceAll()
            return false
        }
    }

    func settle() async {
        for _ in 0..<8 {
            await clock.advanceAll()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

/// Collects `onSectionLayout` deliveries; the callback is main-actor and
/// synchronous, so this is a lock-guarded box readable from the test.
private final class LayoutRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [LeoSectionLayout?] = []

    func append(_ layout: LeoSectionLayout?) {
        lock.lock()
        defer { lock.unlock() }
        stored.append(layout)
    }

    var values: [LeoSectionLayout?] {
        get async {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
    }
}

private actor LayoutDaemon: LeoDaemonClient, LeoSectionLayoutClient {
    private var served: LeoSectionLayout?
    private(set) var fetchCount = 0

    init(served: LeoSectionLayout?) { self.served = served }

    func serve(_ layout: LeoSectionLayout?) { served = layout }

    func fetchLayout() async throws -> LeoSectionLayout? {
        fetchCount += 1
        return served
    }

    func putLayout(baseRev: Int, sections: [LeoAgentSection]) async throws -> LeoSectionLayout { fatalError() }

    func listAgents() async throws -> [LeoAgent] {
        [LeoAgent(name: "alpha", template: nil, repo: nil, workspace: nil, branch: nil, canonicalPath: nil, status: .running, startedAt: "t1", restarts: nil, stoppedReason: nil, wakeOnMessage: nil)]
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
