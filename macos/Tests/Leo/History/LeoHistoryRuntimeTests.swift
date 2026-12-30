import AppKit
import GhosttyKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Back / Forward as `LeoRuntime` wires it: names, pruning, refreshes and
/// the launch restore. A real runtime over a fake daemon and event stream.
@MainActor @Suite(.serialized) struct LeoHistoryRuntimeTests {
    fileprivate static let dispatch = LeoDispatchRef(host: .local, id: "d1")
    /// What the daemon advertises: dispatches listed, and openable.
    fileprivate static let features = ["dispatch_tree", "dispatch_attach"]

    private static func agent(_ name: String) -> LeoSidebarItemID { .agent(LeoAgentRow.ID(host: .local, name: name)) }

    @Test func anEntryIsNamedFromTheRuntimesModel() async throws {
        let fixture = try await Fixture()
        defer { fixture.close() }

        fixture.show(Self.agent("a"), Self.agent("b"))

        #expect(fixture.history.buttons.back == LeoHistoryDestination(item: Self.agent("a"), title: "a"))
    }

    @Test func aDeletedAgentStaysGoneWhenItsNameReturns() async throws {
        let fixture = try await Fixture()
        defer { fixture.close() }
        fixture.show(Self.agent("a"), Self.agent("b"), Self.agent("c"))

        await fixture.relist(["a", "c"])
        await fixture.relist(["a", "b", "c"])

        #expect(fixture.history.buttons.back?.item == Self.agent("a"))
    }

    @Test func aDroppedDaemonDimsTheButtons() async throws {
        let fixture = try await Fixture()
        defer { fixture.close() }
        fixture.show(Self.agent("a"), Self.agent("b"))

        fixture.activity.send(.disconnected(reason: "gone"))
        await fixture.until("the daemon never dropped") { $0.connectivity.isOffline }

        #expect(fixture.history.buttons == LeoHistoryButtons())
    }

    @Test func aRowADragLeftOnScreenIsWhereBackReturns() async throws {
        let fixture = try await Fixture()
        defer { fixture.close() }
        fixture.show(Self.agent("a"))

        fixture.runtime.attachCoordinator.onRowMoved(fixture.session.id, .agent(LeoAgentIdentity(host: .local, name: "b")))
        fixture.show(Self.agent("c"))

        #expect(fixture.history.buttons.back?.item == Self.agent("b"))
    }

    @Test func aLiveDispatchSurvivesADaemonRestartsBaselineGap() async throws {
        let fixture = try await Fixture()
        defer { fixture.close() }
        fixture.show(Self.agent("a"), .dispatch(Self.dispatch), Self.agent("b"))

        await fixture.restartDaemon()

        #expect(fixture.history.buttons.back?.item == .dispatch(Self.dispatch))
    }

    @Test func theDispatchOnScreenSurvivesADaemonRestart() async throws {
        let fixture = try await Fixture()
        defer { fixture.close() }
        fixture.show(Self.agent("a"), .dispatch(Self.dispatch))

        await fixture.restartDaemon()
        fixture.show(Self.agent("b"))

        #expect(fixture.history.buttons.back?.item == .dispatch(Self.dispatch))
    }

    @Test func aLaunchRestoredRowIsWhereBackReturns() throws {
        let restore = try Restore()
        defer { restore.close() }

        try restore.run()
        restore.session.history.didShow(.inbox, cause: .user)

        #expect(restore.session.history.buttons.back?.item == .terminal(restore.surface.id))
    }

    @Test func aLaunchRestoreAddsNoStep() throws {
        let restore = try Restore()
        defer { restore.close() }
        restore.session.history.didShow(.inbox, cause: .user)

        try restore.run()

        // A step would put the Inbox behind the restored row.
        #expect(restore.session.history.buttons.back == nil)
    }

    // MARK: A runtime whose daemon the test drives

    @MainActor private struct Fixture {
        let runtime: LeoRuntime
        let daemon = HistoryDaemon(names: ["a", "b", "c"])
        let activity = HistoryActivity(dispatch: LeoDispatch(id: "d1", name: "helper", status: "running", callerAgent: "a", attachable: true))
        let controller: TerminalController
        let session: LeoWindowSession
        var history: LeoWindowHistory { session.history }

        init() async throws {
            let ghostty = try #require((NSApp.delegate as? AppDelegate)?.ghostty, "needs the app's Ghostty.App")
            runtime = LeoRuntime(
                daemon: daemon, cli: .recordingForTests(), activitySource: activity.source, defaults: LeoInMemoryDefaults(),
                templateFetchRunner: LeoRecordingTemplateRunner(), machineRunner: LeoRecordingTemplateRunner(),
                // A dropped daemon stays dropped: the reconnect never comes due.
                machineRetrySleep: { _ in try await Task.sleep(for: .seconds(3600)) },
                chatClient: FakeChatClient())
            controller = TerminalController(ghostty, withSurfaceTree: .init(), leoIsPlaceholder: true)
            session = runtime.makeWindowSession(for: controller)
            runtime.feeds.start(pollable: false)
            runtime.machines.start(flavor: .socketEvents)
            let model = runtime.model
            await awaitCondition(message: "the dispatch never became openable") {
                await MainActor.run { model.rows.count == 3 && model.dispatchTarget(LeoHistoryRuntimeTests.dispatch) != nil }
            }
        }

        func close() {
            runtime.shutdown()
            controller.closeTabImmediately(registerRedo: false)
        }

        func show(_ items: LeoSidebarItemID...) {
            items.forEach { history.didShow($0, cause: .user) }
        }

        func until(_ message: String, _ isMet: @escaping @MainActor (LeoSidebarSnapshot) -> Bool) async {
            let model = runtime.model
            await awaitCondition(message: message) {
                await MainActor.run { model.snapshot(for: .local).map(isMet) ?? false }
            }
        }

        /// The daemon now lists `names`, and the stream reconnects.
        func relist(_ names: [String]) async {
            await daemon.list(names)
            activity.send(.hello(seq: 1, at: nil, version: "1", serverTime: nil, bootID: "one", features: LeoHistoryRuntimeTests.features))
            // Only a list changes the rows, and the prune runs as it lands.
            await until("never listed \(names)") { Set($0.rows.map(\.name)) == Set(names) }
        }

        /// A new boot: the list lands while connected, and only later the
        /// `/state` baseline naming the dispatches the daemon adopted.
        func restartDaemon() async {
            await activity.hold()
            activity.send(.hello(seq: 1, at: nil, version: "1", serverTime: nil, bootID: "two", features: LeoHistoryRuntimeTests.features))
            await until("never listed without dispatches") {
                $0.connectivity == .connected && $0.listRefreshSucceeded && $0.dispatchChildren.isEmpty
            }
            await activity.release()
            await until("the baseline never landed") { !$0.dispatchChildren.isEmpty }
        }
    }

    // MARK: A launch restore, on the app's own runtime

    /// The app's runtime: a restored window's session is the one its
    /// controller made, and only that runtime knows it.
    @MainActor private struct Restore {
        let runtime: LeoRuntime
        let controller: TerminalController
        let session: LeoWindowSession
        let surface: Ghostty.SurfaceView

        init() throws {
            let delegate = try #require(NSApp.delegate as? AppDelegate)
            let app = try #require(delegate.ghostty.app, "needs the app's Ghostty.App")
            runtime = delegate.leoRuntime
            controller = TerminalController(delegate.ghostty, withSurfaceTree: .init(), leoIsPlaceholder: true)
            session = try #require(controller.leoSession)
            surface = Ghostty.SurfaceView(app, baseConfig: .leoStandIn())
        }

        func run() throws {
            let state = LeoTerminalsRestorableState(.init(
                rows: [.init(id: surface.id, layout: SplitTree(view: surface), focusedPane: surface.id)],
                selectedRow: surface.id))
            try #require(runtime.restoreTerminalRows(state, in: controller), "nothing restored")
        }

        func close() {
            let undoManager = controller.undoManager
            undoManager?.disableUndoRegistration()
            defer { undoManager?.enableUndoRegistration() }
            controller.closeWindowImmediately()
        }
    }
}

/// A daemon that lists whatever the test last named.
private actor HistoryDaemon: LeoDaemonClient {
    private var names: [String]

    init(names: [String]) { self.names = names }

    func list(_ names: [String]) { self.names = names }

    func listAgents() async throws -> [LeoAgent] {
        names.map {
            LeoAgent(
                name: $0, template: nil, repo: nil, workspace: nil, branch: nil, canonicalPath: nil, status: .running,
                startedAt: "2026-12-30T00:00:00Z", restarts: nil, stoppedReason: nil, wakeOnMessage: nil)
        }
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

/// One event stream the test writes to, and a `/state` it can hold back.
private final class HistoryActivity: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [AsyncStream<LeoObserveEvent>.Continuation] = []
    private let state: HistoryState

    init(dispatch: LeoDispatch) { state = HistoryState(dispatch: dispatch) }

    var source: LeoSidebarActivitySource {
        LeoSidebarActivitySource(
            events: { [self] in
                AsyncStream { continuation in
                    continuation.yield(.hello(seq: 1, at: nil, version: "1", serverTime: nil, bootID: "one", features: LeoHistoryRuntimeTests.features))
                    lock.withLock { continuations.append(continuation) }
                }
            },
            observedState: { [state] in await state.fetch() })
    }

    func send(_ event: LeoObserveEvent) {
        lock.withLock { continuations }.forEach { $0.yield(event) }
    }

    func hold() async { await state.hold() }
    func release() async { await state.release() }
}

private actor HistoryState {
    private let dispatch: LeoDispatch
    private var isHeld = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(dispatch: LeoDispatch) { self.dispatch = dispatch }

    func fetch() async -> LeoObservedState {
        if isHeld { await withCheckedContinuation { waiting.append($0) } }
        return LeoObservedState(agents: [], dispatches: [dispatch])
    }

    func hold() { isHeld = true }

    func release() {
        isHeld = false
        waiting.forEach { $0.resume() }
        waiting = []
    }
}
