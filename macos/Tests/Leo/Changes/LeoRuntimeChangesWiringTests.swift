import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A daemon client that also serves turn snapshots, as the real ones do.
private actor LeoFakeTurnSnapshotsDaemon: LeoDaemonClient, LeoTurnSnapshotsClient {
    func listAgents() async throws -> [LeoAgent] { [] }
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
    func turns(agent: String) async throws -> LeoTurnList { LeoTurnList(supported: true) }
    func undoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot { throw LeoTurnError.notUndoable }
    func redoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot { throw LeoTurnError.notRedoable() }
}

/// What the runtime hands each window's Changes model: which review it shares and the two feeds
/// (agent Working, machine connected) it reads.
@MainActor
struct LeoRuntimeChangesWiringTests {
    private func runtime() -> LeoRuntime {
        let activitySource = LeoSidebarActivitySource(events: { AsyncStream { $0.finish() } }, fetchState: { [] })
        let runtime = LeoRuntime(
            daemon: RuntimeTestDaemon(), cli: .recordingForTests(), activitySource: activitySource, defaults: LeoInMemoryDefaults(),
            templateFetchRunner: LeoRecordingTemplateRunner(), machineRunner: LeoRecordingTemplateRunner(), chatClient: FakeChatClient())
        runtime.reviewDrafts = LeoReviewDraftStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("leo-wiring-\(UUID().uuidString)", isDirectory: true))
        return runtime
    }

    private func row(_ name: String, _ activity: LeoActivity) -> LeoAgentRow {
        LeoAgentRow(host: .local, name: name, template: nil, status: .running, activity: activity, actionDetail: nil)
    }

    private func snapshots(_ rows: [LeoAgentRow], host: LeoHostID = .local) -> [LeoHostID: LeoSidebarSnapshot] {
        [host: LeoSidebarSnapshot(rows: rows, connectivity: .connected, generation: 1)]
    }

    // MARK: Which review a window gets

    @Test func windowsOnTheSameAgentOfTheSameMachineShareOneReview() {
        let runtime = runtime()
        defer { runtime.shutdown() }

        let first = runtime.reviewSession(for: .remote("box"), agent: "alfred")
        let second = runtime.reviewSession(for: .remote("box"), agent: "alfred")

        #expect(first === second)
        #expect(first.hostKey == LeoAgentMachineID.id(for: .remote("box")))
    }

    @Test func anotherAgentOrAnotherMachineGetsItsOwnReview() {
        let runtime = runtime()
        defer { runtime.shutdown() }
        let alfred = runtime.reviewSession(for: .remote("box"), agent: "alfred")

        #expect(runtime.reviewSession(for: .remote("box"), agent: "rocket") !== alfred)
        #expect(runtime.reviewSession(for: .remote("other"), agent: "alfred") !== alfred)
        #expect(runtime.reviewSession(for: .local, agent: "alfred") !== alfred)
    }

    @Test func aReviewNoWindowHoldsAnyMoreIsNotHandedToTheNextOne() {
        let runtime = runtime()
        defer { runtime.shutdown() }
        let closed = runtime.reviewSession(for: .local, agent: "alfred")
        closed.attach()
        closed.detach()

        #expect(runtime.reviewSession(for: .local, agent: "alfred") !== closed)
    }

    // MARK: Feeds

    @Test func agentWorkingIsTrueOnlyWhileThatAgentOnThatMachineIsWorking() {
        let subject = CurrentValueSubject<[LeoHostID: LeoSidebarSnapshot], Never>([:])
        var seen: [Bool] = []
        let subscription = LeoRuntime.agentWorkingFeed(subject.eraseToAnyPublisher(), host: .local, name: "alfred").sink { seen.append($0) }
        defer { subscription.cancel() }

        subject.send(snapshots([row("alfred", .idle), row("rocket", .working)]))  // another agent working is not alfred
        subject.send(snapshots([row("alfred", .working)]))
        subject.send(snapshots([row("alfred", .working), row("rocket", .idle)]))  // nothing changed for alfred
        subject.send(snapshots([row("alfred", .working)], host: .remote("box")))  // another machine's alfred is not this one
        subject.send(snapshots([row("alfred", .working)]))

        #expect(seen == [false, true, false, true])
    }

    @Test func theWorkspaceFeedCarriesOnlyAnAbsoluteFolderOfThatAgentOnThatMachine() {
        func rowWith(_ workspace: String?, _ name: String = "alfred") -> LeoAgentRow {
            LeoAgentRow(host: .local, name: name, template: nil, status: .running, activity: .idle, actionDetail: nil, workspace: workspace)
        }
        let subject = CurrentValueSubject<[LeoHostID: LeoSidebarSnapshot], Never>([:])
        var seen: [String?] = []
        let subscription = LeoRuntime.workspaceFeed(subject.eraseToAnyPublisher(), host: .local, name: "alfred").sink { seen.append($0) }
        defer { subscription.cancel() }

        subject.send(snapshots([rowWith("projects/alfred")]))  // relative: Files wouldn't open it either
        subject.send(snapshots([rowWith("/work/alfred")]))
        subject.send(snapshots([rowWith("/work/alfred"), rowWith("/work/rocket", "rocket")]))  // nothing changed for alfred
        subject.send(snapshots([rowWith("/work/moved")]))

        #expect(seen == [nil, "/work/alfred", "/work/moved"])
    }

    @Test func connectedIsTrueOnlyForThatMachinesConnectedState() {
        let subject = CurrentValueSubject<[LeoHostID: LeoHostConnectionState], Never>([:])
        var seen: [Bool] = []
        let subscription = LeoRuntime.reachabilityFeed(subject.eraseToAnyPublisher(), host: .remote("box")).sink { seen.append($0) }
        defer { subscription.cancel() }

        subject.send([.remote("box"): .connecting])
        subject.send([.remote("box"): .connected(socketPath: "/s")])
        subject.send([.remote("box"): .failed(message: "down", hint: nil), .local: .connected(socketPath: "/l")])

        #expect(seen == [false, false, true, false])
    }

    // MARK: Turns

    @Test func turnsNeedTheDaemonsFeatureAndItsOwnClient() {
        let remote = LeoHostID.remote("box")
        let turnsClient = LeoFakeTurnSnapshotsDaemon()
        var asked: [LeoHostID] = []
        func turns(features: [String], client: (any LeoDaemonClient)?) -> LeoAgentTurns? {
            LeoRuntime.agentTurns(
                host: remote, agent: "alfred", features: { $0 == remote ? LeoDaemonFeatures(features) : .none },
                client: { asked.append($0); return client })
        }

        #expect(turns(features: ["turn_snapshots"], client: turnsClient)?.agent == "alfred")
        #expect(asked == [remote])
        #expect(turns(features: ["bridge_turns"], client: turnsClient) == nil)
        #expect(turns(features: ["turn_snapshots"], client: nil) == nil)
        #expect(turns(features: ["turn_snapshots"], client: RuntimeTestDaemon()) == nil)
    }

    /// The Files browser can be anywhere: a turn's git is at the turn's root, or the agent's folder.
    @Test func theTurnsGitIsAtItsRootElseTheAgentsFolder() {
        var made: [String] = []
        var workspace: String? = "/work/alfred"
        let turnSource = LeoRuntime.turnSourceProvider(
            host: .local, workspace: { workspace }, make: { _, directory in
                made.append(directory)
                return nil
            })

        _ = turnSource.source("/work/alfred-worktree")
        _ = turnSource.source(nil)
        workspace = nil
        _ = turnSource.source(nil)

        #expect(made == ["/work/alfred-worktree", "/work/alfred"])
    }

    @Test func theTurnFeedFiresForThatAgentsEventsAndWhenTheFeatureArrives() {
        let events = PassthroughSubject<LeoAgentTurnsChanged, Never>()
        let snapshots = CurrentValueSubject<[LeoHostID: LeoSidebarSnapshot], Never>([:])
        var fired = 0
        let subscription = LeoRuntime.turnChangesFeed(
            events.eraseToAnyPublisher(), snapshots: snapshots.eraseToAnyPublisher(), host: .local, name: "alfred"
        ).sink { fired += 1 }
        defer { subscription.cancel() }

        events.send(LeoAgentTurnsChanged(host: .local, agent: "rocket"))
        events.send(LeoAgentTurnsChanged(host: .remote("box"), agent: "alfred"))
        #expect(fired == 0)
        events.send(LeoAgentTurnsChanged(host: .local, agent: "alfred"))
        #expect(fired == 1)

        let advertised = LeoSidebarSnapshot(
            rows: [], connectivity: .connected, generation: 1, features: LeoDaemonFeatures(["turn_snapshots"]), featuresHost: .local)
        snapshots.send([.local: advertised])
        snapshots.send([.local: advertised])
        #expect(fired == 2)
    }

    @Test func aLocalAgentIsAlwaysConnectedWhateverTheDaemonConnectionDoes() {
        let subject = CurrentValueSubject<[LeoHostID: LeoHostConnectionState], Never>([:])
        var seen: [Bool] = []
        let subscription = LeoRuntime.reachabilityFeed(subject.eraseToAnyPublisher(), host: .local).sink { seen.append($0) }
        defer { subscription.cancel() }

        subject.send([.local: .connecting])
        subject.send([.local: .failed(message: "daemon down", hint: nil)])
        subject.send([:])

        #expect(!seen.isEmpty)
        #expect(seen.allSatisfy { $0 }, "the local files and git don't go through the daemon: \(seen)")
    }
}
