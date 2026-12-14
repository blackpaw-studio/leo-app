import Testing

@testable import LeoKit

struct LeoWhatsNewSelectionTests {
    private func version(_ string: String) -> LeoAppVersion { LeoAppVersion(string)! }

    private func card(_ id: String, _ introducedIn: String, satisfied: Bool = false) -> LeoWhatsNewCandidate {
        LeoWhatsNewCandidate(id: id, introducedIn: version(introducedIn), isSatisfied: satisfied)
    }

    @Test func freshInstallShowsNothingAndRecordsTheCurrentVersion() {
        let launch = LeoWhatsNewSelection.launch(
            lastSeen: nil, install: .fresh, current: version("0.41.4"), cards: [card("a", "0.41.4")])
        #expect(launch.show.isEmpty)
        #expect(launch.record == version("0.41.4"))
    }

    @Test func existingInstallWithNoStoredVersionUsesTheBaseline() {
        let launch = LeoWhatsNewSelection.launch(
            lastSeen: nil, install: .existing, current: version("0.41.4"),
            cards: [card("new", "0.41.4"), card("old", "0.41.3")])
        #expect(launch.show == ["new"])
        #expect(launch.record == version("0.41.4"))
    }

    @Test func upgradeShowsOnlyCardsNewerThanLastSeen() {
        let launch = LeoWhatsNewSelection.launch(
            lastSeen: version("0.41.4"), install: .existing, current: version("0.41.10"),
            cards: [card("seen", "0.41.4"), card("fresh", "0.41.9"), card("latest", "0.41.10")])
        #expect(launch.show == ["fresh", "latest"])
    }

    @Test func cardsForAFutureReleaseStayHidden() {
        let launch = LeoWhatsNewSelection.launch(
            lastSeen: version("0.41.3"), install: .existing, current: version("0.41.4"),
            cards: [card("next", "0.42.0")])
        #expect(launch.show.isEmpty)
    }

    @Test func satisfiedCardsAreHiddenAndTheVersionIsStillRecorded() {
        let launch = LeoWhatsNewSelection.launch(
            lastSeen: version("0.41.3"), install: .existing, current: version("0.41.4"),
            cards: [card("done", "0.41.4", satisfied: true)])
        #expect(launch.show.isEmpty)
        #expect(launch.record == version("0.41.4"))
    }

    @Test func nothingQualifyingShowsNothingAndRecordsTheVersion() {
        let launch = LeoWhatsNewSelection.launch(
            lastSeen: version("0.41.4"), install: .existing, current: version("0.41.4"), cards: [card("seen", "0.41.4")])
        #expect(launch.show.isEmpty)
        #expect(launch.record == version("0.41.4"))
    }

    @Test func allListsEveryCardNewestFirstWithDoneFlags() {
        let entries = LeoWhatsNewSelection.all([
            card("old", "0.41.4", satisfied: true), card("newest", "0.41.10"), card("mid", "0.41.9", satisfied: true),
        ])
        #expect(entries.map(\.id) == ["newest", "mid", "old"])
        #expect(entries.map(\.isDone) == [false, true, true])
    }

    @Test func setupAboutToShowMeansAFreshInstall() {
        let kind = LeoInstallKind.derive(stateAtLaunch: .pending, setupWillShow: true, agentCount: 0, customTemplateCount: 0)
        #expect(kind == .fresh)
    }

    @Test func agentsOrTemplatesMeanAnExistingInstall() {
        #expect(LeoInstallKind.derive(stateAtLaunch: .pending, setupWillShow: false, agentCount: 2, customTemplateCount: 0) == .existing)
        #expect(LeoInstallKind.derive(stateAtLaunch: .pending, setupWillShow: false, agentCount: 0, customTemplateCount: 1) == .existing)
    }

    @Test(arguments: [LeoOnboardingState.completed, .skipped])
    func setupFinishedEarlierMeansAnExistingInstall(state: LeoOnboardingState) {
        #expect(LeoInstallKind.derive(stateAtLaunch: state, setupWillShow: false, agentCount: 0, customTemplateCount: 0) == .existing)
    }

    @Test func emptyPendingInstallThatWontShowSetupIsFresh() {
        let kind = LeoInstallKind.derive(stateAtLaunch: .pending, setupWillShow: false, agentCount: 0, customTemplateCount: 0)
        #expect(kind == .fresh)
    }
}
