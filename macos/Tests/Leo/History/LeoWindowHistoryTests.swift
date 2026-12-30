import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// One window's Back / Forward, seen through what its buttons would do.
@MainActor struct LeoWindowHistoryTests {
    @MainActor private final class Fixture {
        let window = LeoWindowID()
        var instant = ContinuousClock.now
        /// Entries that can't be shown right now.
        var unavailable: Set<LeoSidebarItemID> = []
        private(set) lazy var history: LeoWindowHistory = {
            let history = LeoWindowHistory(window: window) { [unowned self] in instant }
            history.title = { [unowned self] in unavailable.contains($0) ? nil : "title" }
            return history
        }()

        var back: LeoSidebarItemID? { history.buttons.back?.item }
        var forward: LeoSidebarItemID? { history.buttons.forward?.item }

        func show(_ item: LeoSidebarItemID?, _ cause: LeoShowCause = .user) { history.didShow(item, cause: cause) }
        func goBack() {
            guard let back else { return }
            show(back, .history(origin: window, .back))
        }
        func wait(_ duration: Duration) { instant = instant.advanced(by: duration) }
    }

    private let a = LeoSidebarItemID.agent(LeoAgentID(host: .local, name: "a"))
    private let b = LeoSidebarItemID.agent(LeoAgentID(host: .local, name: "b"))
    private let c = LeoSidebarItemID.agent(LeoAgentID(host: .local, name: "c"))
    private let d = LeoSidebarItemID.agent(LeoAgentID(host: .local, name: "d"))

    @Test func backGoesToWhatWasShownBeforeAndForwardReturns() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        #expect(window.back == a)
        #expect(window.forward == nil)
        window.goBack()
        #expect(window.back == nil)
        #expect(window.forward == b)
    }

    @Test func rowsLeftWithinASecondOfSteppingArePassedOver() {
        let window = Fixture()
        window.show(a)
        window.show(b, .rowStep)
        window.wait(.milliseconds(500))
        window.show(c, .rowStep)
        #expect(window.back == a)
    }

    @Test func aRowSteppedOntoAndHeldIsKept() {
        let window = Fixture()
        window.show(a)
        window.show(b, .rowStep)
        window.wait(.seconds(1))
        window.show(c, .rowStep)
        #expect(window.back == b)
    }

    @Test func steppingBackOntoThePreviousRowKeepsItThroughTheNextClick() {
        let window = Fixture()
        window.show(a)
        window.show(b, .rowStep)
        window.show(a, .rowStep)
        window.show(c)
        #expect(window.back == a)
        window.goBack()
        #expect(window.back == nil)
    }

    @Test func clickingTheRowSteppedOntoKeepsIt() {
        let window = Fixture()
        window.show(a)
        window.show(b, .rowStep)
        window.show(b)
        window.show(c)
        #expect(window.back == b)
    }

    @Test func anAutomaticShowAddsNoStep() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.history.prune { $0 == b }
        window.show(c, .automatic)
        #expect(window.back == a)
        window.goBack()
        #expect(window.forward == nil, "c was never added")
    }

    @Test func theStartingRowAloneLeavesBackDimmed() {
        let window = Fixture()
        window.show(a, .automatic)
        #expect(window.back == nil)
        #expect(window.forward == nil)
    }

    @Test func theFirstMoveMakesTheStartingRowReachable() {
        let window = Fixture()
        window.show(a, .automatic)
        window.show(b)
        #expect(window.back == a)
    }

    @Test func aNeighbourThatTookOverIsReachableAfterTheNextMove() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.history.prune { $0 == b }
        window.show(c, .automatic)
        window.show(d)
        #expect(window.back == c)
        window.goBack()
        #expect(window.back == a)
    }

    @Test func aDeletedShownRowIsNeverRecorded() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.history.prune { $0 == b }
        window.show(c)
        #expect(window.back == a)
    }

    @Test func showingWhatIsAlreadyShownAddsNothing() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.show(b)
        #expect(window.back == a)
        window.goBack()
        #expect(window.back == nil, "one copy of b")
    }

    @Test func theStartScreenIsNotAStep() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.history.prune { $0 == b }
        window.show(nil)
        #expect(window.back == a)
        #expect(window.forward == nil)
    }

    @Test func goingBackInAnotherWindowDoesNotMoveThisOne() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.show(a, .history(origin: LeoWindowID(), .back))
        #expect(window.forward == nil)
    }

    @Test func anEntryThatCannotBeShownIsSkippedUntilItCan() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.show(c)
        window.unavailable = [b]
        window.history.refresh()
        #expect(window.back == a)
        window.unavailable = []
        window.history.refresh()
        #expect(window.back == b)
    }

    /// A finished dispatch stays in history: neither way may offer a step
    /// that would show what is already on screen.
    @Test func aGoneEntryBetweenTwoCopiesOfOneAgentIsNotAStep() {
        let window = Fixture()
        window.show(b)
        window.show(a)
        window.show(d)
        window.show(a)
        window.unavailable = [d]
        window.history.refresh()

        #expect(window.back == b)
        window.goBack()
        #expect(window.forward == a)
        window.show(window.forward, .history(origin: window.window, .forward))
        #expect(window.forward == nil)
        #expect(window.back == b)
    }

    @Test func aRefreshThatChangesNothingPublishesNothing() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        var changes = 0
        let watch = window.history.objectWillChange.sink { changes += 1 }
        window.history.refresh()
        #expect(changes == 0)
        watch.cancel()
    }

    @Test func aPrunedAgentRespawnedUnderTheSameNameRecordsAgain() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.history.prune { $0 == b }
        window.show(b)
        #expect(window.back == a)
        window.goBack()
        #expect(window.forward == b)
    }

    @Test func aReplacedEntryCarriesOver() {
        let window = Fixture()
        window.show(a)
        window.show(b)
        window.history.replace(a, with: c)
        #expect(window.back == c)
    }
}
