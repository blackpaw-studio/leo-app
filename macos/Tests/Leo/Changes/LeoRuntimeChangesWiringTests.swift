import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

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
