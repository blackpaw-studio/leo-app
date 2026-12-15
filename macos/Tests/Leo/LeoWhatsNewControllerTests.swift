import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// What's New introduces features once, on the first launch after the update
/// that ships them: never to a fresh install, never twice.
@MainActor struct LeoWhatsNewControllerTests {
    private let defaults = LeoInMemoryDefaults()
    private let presenter = SpyPresenter()
    private let satisfied = Flag()

    final class Flag { var isSet = false }

    @MainActor final class SpyPresenter: LeoWhatsNewPresenting {
        private(set) var presented: [LeoWhatsNewSheetModel] = []
        var isShowing = false
        func present(_ model: LeoWhatsNewSheetModel) {
            presented.append(model)
            isShowing = true
        }

        func dismiss() -> Bool {
            defer { isShowing = false }
            return isShowing
        }
    }

    private func card(
        _ id: String, _ introducedIn: String = "0.41.4", grants: Bool = true, symbol: String = "star"
    ) -> LeoWhatsNewCard {
        let satisfied = satisfied
        return LeoWhatsNewCard(
            id: id, introducedIn: LeoAppVersion(introducedIn)!, symbol: symbol, title: "Title \(id)", body: "Body \(id)",
            action: LeoWhatsNewCard.Action(label: "Turn On", run: { grants }), isSatisfied: { satisfied.isSet })
    }

    private func controller(current: String? = "0.41.4", cards: [LeoWhatsNewCard]? = nil) -> LeoWhatsNewController {
        LeoWhatsNewController(
            store: LeoWhatsNewStore(defaults: defaults), current: current.flatMap(LeoAppVersion.init), cards: cards ?? [card("a")],
            presenter: presenter, openSystemSettings: {})
    }

    @Test func anExistingInstallWithAnUnsatisfiedCardSeesItOnceAndTheVersionIsRecorded() {
        controller().installDecided(.existing)
        #expect(presenter.presented.count == 1)
        #expect(presenter.presented.first?.items.map(\.card.id) == ["a"])
        #expect(LeoWhatsNewStore(defaults: defaults).lastSeen == LeoAppVersion("0.41.4"))
    }

    @Test func aRelaunchDoesNotShowItAgain() {
        controller().installDecided(.existing)
        controller().installDecided(.existing)
        #expect(presenter.presented.count == 1)
    }

    @Test func theSameLaunchDecidingTwiceShowsOnce() {
        let launch = controller()
        launch.installDecided(.existing)
        launch.installDecided(.existing)
        #expect(presenter.presented.count == 1)
    }

    @Test func aFreshInstallSeesNothingButTheVersionIsRecorded() {
        controller().installDecided(.fresh)
        #expect(presenter.presented.isEmpty)
        #expect(LeoWhatsNewStore(defaults: defaults).lastSeen == LeoAppVersion("0.41.4"))
    }

    @Test func aSatisfiedCardIsNotShownOnLaunch() {
        satisfied.isSet = true
        controller().installDecided(.existing)
        #expect(presenter.presented.isEmpty)
        #expect(LeoWhatsNewStore(defaults: defaults).lastSeen == LeoAppVersion("0.41.4"))
    }

    @Test func anUnreadableAppVersionShowsAndRecordsNothing() {
        controller(current: nil).installDecided(.existing)
        #expect(presenter.presented.isEmpty)
        #expect(LeoWhatsNewStore(defaults: defaults).lastSeen == nil)
    }

    @Test func showAllListsEveryCardNewestFirstWithSatisfiedOnesDone() {
        satisfied.isSet = true
        let cards = [card("old", "0.41.4"), card("new", "0.41.10")]
        controller(current: "0.41.10", cards: cards).showAll()
        let model = presenter.presented.last
        #expect(model?.items.map(\.card.id) == ["new", "old"])
        #expect(model?.items.map(\.state) == [.done, .done])
        #expect(model?.title == "What's new in Leo 0.41.10")
    }

    @Test func aGrantedActionMarksTheCardDone() async {
        controller().installDecided(.existing)
        let model = presenter.presented[0]
        await model.perform("a")
        #expect(model.items[0].state == .done)
    }

    @Test func aDeniedActionNeedsPermission() async {
        controller(cards: [card("a", grants: false)]).installDecided(.existing)
        let model = presenter.presented[0]
        await model.perform("a")
        #expect(model.items[0].state == .needsPermission)
    }

    @Test func versionComesFromTheBundle() {
        #expect(LeoWhatsNewVersion.current(info: ["CFBundleShortVersionString": "0.41.4"], environment: [:]) == LeoAppVersion("0.41.4"))
        #expect(LeoWhatsNewVersion.current(info: [:], environment: [:]) == nil)
    }

    @Test func quittingEndsTheSheetOnlyWhileItIsUp() {
        let presenter = SpyPresenter()
        let controller = LeoWhatsNewController(
            store: LeoWhatsNewStore(defaults: LeoInMemoryDefaults()), current: LeoAppVersion("0.41.4"),
            cards: [card("a")], presenter: presenter, openSystemSettings: {})
        #expect(!controller.endSheetForQuit())

        controller.showAll()
        #expect(controller.endSheetForQuit())
        #expect(!controller.endSheetForQuit())
    }
}
