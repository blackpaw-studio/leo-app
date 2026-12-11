import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The toolbar's Changes button and totals come from the row's workspace, not from Files having been opened:
/// the model reads as soon as the row is on screen with a folder, and only then.
@MainActor
struct LeoChangesStartsWithTheRowTests {
    private func rig(
        known: CurrentValueSubject<String?, Never> = .init("/repo"), _ configure: (inout LeoFakeChangesSource.State) -> Void = { _ in }
    ) -> LeoChangesRig {
        LeoChangesRig(LeoFakeChangesSource(configure)) { $0.workspace = known.eraseToAnyPublisher() }
    }

    private func button(_ rig: LeoChangesRig) -> LeoToolbarToolState.ChangesInfo? {
        LeoToolbarToolState.ChangesInfo.make(for: rig.model, isFront: false)
    }

    private static func changed(_ state: inout LeoFakeChangesSource.State) {
        state.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt", add: 5, del: 2)])
        state.loaded["a.txt"] = LeoChangesFixtures.loaded("a.txt", add: 5, del: 2)
    }

    @Test func aRepositoryRowOnScreenShowsItsTotalsWithoutFilesEverOpening() async {
        let rig = rig(Self.changed)

        rig.model.setOnScreen(true)
        await leoWaitUntil { rig.model.phase == .ready }

        #expect(button(rig)?.totals.additions == 5)
        #expect(button(rig)?.totals.deletions == 2)
    }

    @Test func aFolderThatIsNotARepositoryNeverShowsTheButton() async {
        let rig = rig { $0.root = nil }

        rig.model.setOnScreen(true)
        await leoWaitUntil { rig.model.phase == .notRepository }

        #expect(button(rig) == nil)
    }

    @Test func aRowOffScreenReadsNothing() async {
        let rig = rig(Self.changed)

        rig.model.setOnScreen(false)
        for _ in 0..<20 { await Task.yield() }

        #expect(rig.source.calls.isEmpty)
        #expect(button(rig) == nil)
    }

    @Test func aRowWithoutAWorkspaceReadsNothingUntilItReportsOne() async {
        let known = CurrentValueSubject<String?, Never>(nil)
        let rig = rig(known: known, Self.changed)
        rig.model.setOnScreen(true)
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.source.calls.isEmpty, "nothing to ask git about yet")

        known.send("/repo")
        await leoWaitUntil { rig.model.phase == .ready }

        #expect(button(rig)?.totals.additions == 5)
    }

    @Test func leavingTheScreenBeforeTheFolderIsKnownDoesNotStartIt() async {
        let known = CurrentValueSubject<String?, Never>(nil)
        let rig = rig(known: known, Self.changed)
        rig.model.setOnScreen(true)
        rig.model.setOnScreen(false)

        known.send("/repo")
        for _ in 0..<20 { await Task.yield() }

        #expect(rig.source.calls.isEmpty)
    }

    @Test func onScreenAloneDoesNotStartThePoll() async {
        let rig = rig(Self.changed)
        rig.working.send(true)

        rig.model.setOnScreen(true)
        await leoWaitUntil { rig.model.phase == .ready }

        #expect(!rig.model.isPolling, "polling still waits for the navigator or tab to be showing")
    }

    // MARK: Only the totals, until someone opens it

    private func selfOpened(known: CurrentValueSubject<String?, Never> = .init("/repo")) async -> LeoChangesRig {
        let rig = rig(known: known, Self.changed)
        rig.model.setOnScreen(true)
        await leoWaitUntil { rig.model.phase == .ready }
        return rig
    }

    @Test func aSelfOpenedRowReadsNoDiffsAtFirst() async {
        let rig = await selfOpened()

        #expect(rig.source.diffCalls.isEmpty, "the totals come from the list")
        #expect(button(rig)?.totals.additions == 5)
    }

    @Test func aSelfOpenedRowDoesNoFullDiffLoadAtTurnEndOrReconnect() async {
        let rig = await selfOpened()
        rig.source.clearCalls()

        rig.working.send(true)
        rig.working.send(false)
        await rig.model.settle()
        rig.connection.send(false)
        rig.connection.send(true)
        await rig.model.settle()

        #expect(rig.source.diffCalls.isEmpty, "only status and the list, enough for the totals")
        #expect(rig.source.listCalls == 2, "one list for the turn end, one for the reconnect")
    }

    @Test func aSelfOpenedRowOffScreenReadsNothingAtTurnEnd() async {
        let rig = await selfOpened()
        rig.model.setOnScreen(false)
        rig.source.clearCalls()

        rig.working.send(true)
        rig.working.send(false)
        await rig.model.settle()

        #expect(rig.source.calls.isEmpty)
    }

    @Test func aRowComingBackOnScreenCatchesUpOnATurnItMissed() async {
        let rig = await selfOpened()
        rig.model.setOnScreen(false)
        rig.working.send(true)
        rig.working.send(false)
        await rig.model.settle()
        rig.source.clearCalls()

        rig.model.setOnScreen(true)
        await rig.model.settle()

        #expect(rig.source.listCalls == 1)
        #expect(rig.source.diffCalls.isEmpty)
    }

    @Test func openingChangesThenDoesTheFullLoad() async {
        let rig = await selfOpened()

        await rig.model.open()

        #expect(rig.source.diffCalls == [["a.txt"]])
        #expect(rig.model.files.first?.state == .loaded)
    }

    @Test func aTurnEndOnARowTheUserOpenedStillReloadsEveryDiff() async {
        let rig = await selfOpened()
        await rig.model.open()
        rig.source.clearCalls()

        rig.working.send(true)
        rig.working.send(false)
        await rig.model.settle()

        #expect(rig.source.diffCalls == [["a.txt"]])
    }

    // MARK: The agent's folder moves

    @Test func aMovedFolderIsRediscoveredInsteadOfKeepingTheOldRoot() async {
        let known = CurrentValueSubject<String?, Never>("/repo")
        let rig = await selfOpened(known: known)
        #expect(rig.model.root == "/repo")

        rig.source.update { $0.root = "/moved"; $0.prefix = "sub/" }
        known.send("/elsewhere")
        await leoWaitUntil { rig.model.root == "/moved" }

        #expect(rig.model.root == "/moved")
        #expect(rig.model.rootPrefix == "sub/")
    }

    @Test func theOldTreeIsGoneAtOnceWhenTheFolderMoves() async {
        let known = CurrentValueSubject<String?, Never>("/repo")
        let rig = await selfOpened(known: known)

        known.send("/elsewhere")

        #expect(rig.model.root == nil, "nothing resolves against the old tree while the new one is read")
    }

    @Test func aFolderReportedAgainUnchangedKeepsWhatWasFound() async {
        let known = CurrentValueSubject<String?, Never>("/repo")
        let rig = await selfOpened(known: known)

        known.send("/repo")

        #expect(rig.model.root == "/repo")
    }
}
