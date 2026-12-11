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
        known: CurrentValueSubject<Bool, Never> = .init(true), _ configure: (inout LeoFakeChangesSource.State) -> Void = { _ in }
    ) -> LeoChangesRig {
        LeoChangesRig(LeoFakeChangesSource(configure)) { $0.workspaceKnown = known.eraseToAnyPublisher() }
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
        let known = CurrentValueSubject<Bool, Never>(false)
        let rig = rig(known: known, Self.changed)
        rig.model.setOnScreen(true)
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.source.calls.isEmpty, "nothing to ask git about yet")

        known.send(true)
        await leoWaitUntil { rig.model.phase == .ready }

        #expect(button(rig)?.totals.additions == 5)
    }

    @Test func leavingTheScreenBeforeTheFolderIsKnownDoesNotStartIt() async {
        let known = CurrentValueSubject<Bool, Never>(false)
        let rig = rig(known: known, Self.changed)
        rig.model.setOnScreen(true)
        rig.model.setOnScreen(false)

        known.send(true)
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
}
