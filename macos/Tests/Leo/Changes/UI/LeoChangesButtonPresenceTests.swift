import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Changes button appears only once the row's folder is known to be a repository, so it never
/// shows while the first load is pending or failing and then vanishes on a folder that isn't one.
@MainActor
struct LeoChangesButtonPresenceTests {
    private func info(_ configure: (inout LeoFakeChangesSource.State) -> Void, open: Bool = true) async -> LeoToolbarToolState.ChangesInfo? {
        let rig = LeoChangesRig(LeoFakeChangesSource(configure))
        if open { await rig.model.open() }
        return LeoToolbarToolState.ChangesInfo.make(for: rig.model, isFront: false)
    }

    @Test func absentBeforeAnythingHasLoaded() async {
        #expect(await info({ _ in }, open: false) == nil)
    }

    @Test func absentWhenTheFolderIsNotARepository() async {
        #expect(await info { $0.root = nil } == nil)
    }

    @Test func absentWhenTheFirstLoadFails() async {
        #expect(await info { $0.failure = LeoGitError.unaddressablePath("x") } == nil)
    }

    @Test func presentOnceTheRepositoryLoaded() async {
        let shown = await info {
            $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt", add: 5, del: 2)])
            $0.loaded["a.txt"] = LeoChangesFixtures.loaded("a.txt", add: 5, del: 2)
        }

        #expect(shown?.totals.additions == 5)
        #expect(shown?.isFront == false)
    }

    @Test func staysPresentWhenALaterRefreshFails() async {
        let source = LeoFakeChangesSource { $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")]) }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        source.update { $0.failure = LeoGitError.unaddressablePath("x") }

        await rig.model.refresh()

        #expect(LeoToolbarToolState.ChangesInfo.make(for: rig.model, isFront: true)?.isFront == true)
    }
}
