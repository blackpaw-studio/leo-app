import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoChangesTurnModelTests {
    private let two = LeoDiffScope.turn(LeoTurnFixtures.range(2))

    @Test func turnContentComesOnlyFromTheTurnSourceAndBadgesStillUpdate() async {
        let badges = ["dirty.swift": LeoGitBadge.modified]
        let rig = LeoTurnRig(source: LeoFakeChangesSource { $0.probe = LeoChangesProbe(head: "h1", entries: [], badges: badges) })
        await rig.open()
        rig.source.clearCalls()

        await rig.model.setScope(two)

        #expect(rig.model.files.map(\.path) == ["turn2.swift"] && rig.model.files.first?.state == .loaded)
        #expect(rig.model.phase == .ready)
        #expect(rig.model.turnRoot == "/turn-root")
        #expect(rig.turnRoots.allSatisfy { $0 == "/turn-root" } && !rig.turnRoots.isEmpty)
        #expect(rig.model.gitBadges == badges)
        #expect(rig.source.listCalls == 0 && rig.source.diffCalls.isEmpty)
    }

    @Test func aFilesRootThatIsNotARepositoryNeverBlocksATurn() async {
        let rig = LeoTurnRig(source: LeoFakeChangesSource { $0.root = nil })
        await rig.open()

        await rig.model.setScope(two)

        #expect(rig.model.phase == .ready)
        #expect(rig.model.files.map(\.path) == ["turn2.swift"])
    }

    @Test func openingReconnectingTheDaemonAndTheAgentGoingIdleRefreshTheList() async {
        let rig = LeoTurnRig()
        await rig.open()
        #expect(rig.client.listCalls == 1)
        #expect(rig.model.turnList?.turns.map(\.seq) == [2, 1])

        rig.turnChanges.send()
        await rig.model.settle()
        #expect(rig.client.listCalls == 2)

        rig.base.working.send(true)
        rig.base.working.send(false)
        await rig.model.settle()
        #expect(rig.client.listCalls == 3)

        rig.base.connection.send(false)
        rig.base.connection.send(true)
        await rig.model.settle()
        #expect(rig.client.listCalls == 4)
    }

    @Test func nothingRefreshesTheListBeforeChangesIsOpened() async {
        let rig = LeoTurnRig()

        rig.turnChanges.send()
        await rig.model.settle()

        #expect(rig.client.listCalls == 0)
    }

    @Test func refreshesNeverReloadALoadedTurnDiff() async {
        let rig = LeoTurnRig()
        await rig.open()
        await rig.model.setScope(two)
        let (lists, diffs) = (rig.turnSource.listCalls, rig.turnSource.diffCalls.count)

        await rig.model.refresh(.poll)
        await rig.model.refresh(.agentIdle)
        await rig.model.refresh(.save(path: "turn2.swift"))
        await rig.model.refresh(.open)

        #expect(rig.turnSource.listCalls == lists && rig.turnSource.diffCalls.count == diffs)
        #expect(rig.model.files.map(\.path) == ["turn2.swift"])
    }

    @Test func leavingMidLoadDoesNotPublishTheTurnAndReturningToAllChangesReloadsIt() async {
        let gate = LeoDiffGate()
        let source = LeoFakeChangesSource {
            $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("all.swift")])
        }
        let rig = LeoTurnRig(source: source)
        rig.turnSource.update { $0.diffGate = gate }
        await rig.open()
        #expect(rig.model.files.map(\.path) == ["all.swift"])

        let turn = Task { await rig.model.setScope(two) }
        await leoWaitUntil { !rig.turnSource.diffCalls.isEmpty }
        await rig.model.setScope(.allChanges)
        await gate.open()
        await turn.value
        await rig.model.settle()

        #expect(rig.model.changeSet?.scope == .allChanges)
        #expect(rig.model.files.map(\.path) == ["all.swift"])
    }

    @Test func anUnsupportedAgentIsReportedSo() async {
        let rig = LeoTurnRig()
        rig.client.update { $0.list = LeoTurnList(supported: false, reason: "not_git") }
        await rig.open()
        #expect(rig.model.turnList?.supported == false)

        rig.client.update { $0.listFailure = LeoTurnError.unsupported(reason: "harness") }
        rig.turnChanges.send()
        await rig.model.settle()
        #expect(rig.model.turnList == LeoTurnList(supported: false, reason: "harness"))
    }

    @Test func aDaemonWithoutTheCapabilityHasNoList() async {
        let rig = LeoTurnRig(hasClient: false)

        await rig.open()

        #expect(rig.model.turnList == nil && rig.client.calls.isEmpty)
    }

    @Test func aFailedListCallKeepsTheLastListAndDoesNotMarkTheReviewStale() async {
        let rig = LeoTurnRig()
        await rig.open()
        rig.client.update { $0.listFailure = LeoDaemonError.transport("gone") }

        rig.turnChanges.send()
        await rig.model.settle()

        #expect(rig.model.turnList?.turns.map(\.seq) == [2, 1])
        #expect(!rig.model.isStale)
    }

    @Test func theNewestListRequestWins() async {
        let gate = LeoDiffGate()
        let rig = LeoTurnRig()
        await rig.open()
        rig.client.update {
            $0.listGate = gate
            $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(1)])
        }
        rig.turnChanges.send()
        await leoWaitUntil { rig.client.listCalls == 2 }
        rig.client.update {
            $0.listGate = nil
            $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(3)])
        }
        rig.turnChanges.send()
        await leoWaitUntil { rig.model.turnList?.turns.map(\.seq) == [3] }
        await gate.open()
        await rig.model.settle()

        #expect(rig.model.turnList?.turns.map(\.seq) == [3])
    }

    @Test func aTurnPrunedBeforeItLoadsSaysSo() async {
        let rig = LeoTurnRig()
        await rig.open()
        rig.turnSource.update { $0.failure = LeoGitError.failed(status: 128, stderr: "bad object") }
        rig.client.update { $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(3)]) }

        await rig.model.setScope(two)

        #expect(rig.model.phase == .unavailable("This turn is no longer available"))
    }

    @Test func aDiffAlreadyOnScreenStaysWhenItsTurnIsPruned() async {
        let rig = LeoTurnRig()
        await rig.open()
        await rig.model.setScope(two)
        rig.turnSource.update { $0.failure = LeoGitError.failed(status: 128, stderr: "bad object") }
        rig.client.update { $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(3)]) }

        await rig.model.refresh(.manual)

        #expect(rig.model.files.map(\.path) == ["turn2.swift"])
        #expect(rig.model.phase == .ready && !rig.model.isStale)
    }

    /// A large file of the turn is loaded by the turn's git, not the Files root's.
    @Test func loadAnywayUsesTheTurnSource() async {
        let rig = LeoTurnRig()
        rig.turnSource.update {
            $0.lists[two] = LeoChangesFixtures.set(
                [LeoChangedFile(diff: LeoChangesFixtures.diff("big.txt").withoutHunks, state: .large, additions: 9_000, deletions: 0)],
                scope: two, base: nil)
        }
        await rig.open()
        await rig.model.setScope(two)

        await rig.model.loadAnyway("big.txt")

        #expect(rig.turnSource.diffCalls == [["big.txt"]])
        #expect(rig.source.diffCalls.isEmpty)
        #expect(rig.model.files.first?.state == .loaded)
    }

    /// The daemon's `agent_turns_changed` refresh can overtake the one an Undo asked for, and fail:
    /// the older answer is still the newest there is.
    @Test func aFailedNewerListRequestKeepsTheOlderAnswerStillOnTheWay() async {
        let rig = LeoTurnRig()
        await rig.open()
        let gate = LeoDiffGate()
        rig.client.update {
            $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(3)])
            $0.listGate = gate
        }
        let asked = rig.client.listCalls
        let older = Task { await rig.model.refreshTurns() }
        await leoWaitUntil { rig.client.listCalls > asked }
        rig.client.update {
            $0.listGate = nil
            $0.listFailure = LeoGitError.failed(status: 1, stderr: "offline")
        }
        await rig.model.refreshTurns()

        await gate.open()
        await older.value

        #expect(rig.model.turnList?.turns.map(\.seq) == [3])
    }

    @Test func anOlderListAnswerNeverReplacesANewerOne() async {
        let rig = LeoTurnRig()
        await rig.open()
        let gate = LeoDiffGate()
        rig.client.update {
            $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(3)])
            $0.listGate = gate
        }
        let asked = rig.client.listCalls
        let older = Task { await rig.model.refreshTurns() }
        await leoWaitUntil { rig.client.listCalls > asked }
        rig.client.update {
            $0.listGate = nil
            $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(4)])
        }
        await rig.model.refreshTurns()

        await gate.open()
        await older.value

        #expect(rig.model.turnList?.turns.map(\.seq) == [4])
    }

    /// The old worktree still holds the turn's commits, so nothing may be read with the old list.
    @Test func aMovedWorkspaceWaitsForTheNewListBeforeLoadingTheTurn() async {
        let workspace = CurrentValueSubject<String?, Never>("/old")
        let rig = LeoTurnRig { $0.workspace = workspace.eraseToAnyPublisher() }
        await rig.open()
        await rig.model.setScope(two)
        let gate = LeoDiffGate()
        rig.client.update {
            $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(2)], root: "/new-root")
            $0.listGate = gate
        }
        let asked = rig.turnRoots.count

        workspace.send("/new")
        for _ in 0..<50 { await Task.yield() }

        #expect(rig.turnRoots.count == asked)
        #expect(rig.model.changeSet == nil && rig.model.pathRoot == nil)
        await gate.open()
        await rig.model.settle()
        #expect(rig.turnRoots.dropFirst(asked).allSatisfy { $0 == "/new-root" })
        #expect(rig.model.files.map(\.path) == ["turn2.swift"])
    }

    /// The daemon can report the new root before the row's workspace says it moved.
    @Test func aListWithAnotherRootReloadsTheShownTurnFromIt() async {
        let rig = LeoTurnRig()
        await rig.open()
        await rig.model.setScope(two)
        rig.client.update { $0.list = LeoTurnFixtures.list([LeoTurnFixtures.turn(2)], root: "/new-root") }
        let asked = rig.turnRoots.count

        await rig.model.refreshTurns()
        await rig.model.settle()

        #expect(rig.turnRoots.dropFirst(asked).contains("/new-root"))
        #expect(rig.model.files.map(\.path) == ["turn2.swift"])
    }
}
