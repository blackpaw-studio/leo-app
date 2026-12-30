import Foundation
import Testing

@testable import Ghostty

/// Back / Forward: the history itself, without windows or AppKit.
struct LeoNavigationHistoryTests {
    private let a = LeoSidebarItemID.terminal(UUID())
    private let b = LeoSidebarItemID.terminal(UUID())
    private let c = LeoSidebarItemID.terminal(UUID())

    private func visited(_ items: LeoSidebarItemID...) -> LeoNavigationHistory {
        items.reduce(LeoNavigationHistory()) { $0.visiting($1) }
    }

    @Test func aVisitBecomesCurrentAndKeepsWhatWasBefore() {
        let history = visited(a, b)
        #expect(history.back == [a])
        #expect(history.current == b)
        #expect(history.forward.isEmpty)
    }

    @Test func visitingTheCurrentEntryAgainChangesNothing() {
        let history = visited(a, b, c).goingBack(to: b)
        #expect(history.visiting(b) == history, "not even the forward entries")
    }

    @Test func aVisitAfterGoingBackDropsTheForwardEntries() {
        let history = visited(a, b).goingBack(to: a).visiting(c)
        #expect(history.back == [a])
        #expect(history.current == c)
        #expect(history.forward.isEmpty)
    }

    @Test func goingBackThenForwardKeepsEveryEntryIncludingSkippedOnes() {
        let start = visited(a, b, c)
        let skippedB = start.goingBack(to: a)
        #expect(skippedB.current == a)
        #expect(skippedB.forward == [b, c])
        #expect(skippedB.goingForward(to: c) == start)
    }

    @Test func movingToAnEntryThatIsNotThereChangesNothing() {
        let history = visited(a, b)
        #expect(history.goingBack(to: c) == history)
        #expect(history.goingForward(to: a) == history)
    }

    @Test func nearestSkipsWhatThePredicateRefuses() {
        let history = visited(a, b, c)
        #expect(history.nearest(.back) { _ in true } == b)
        #expect(history.nearest(.back) { $0 != b } == a)
        #expect(history.nearest(.forward) { _ in true } == nil)
        #expect(history.goingBack(to: a).nearest(.forward) { _ in true } == b)
    }

    @Test func theLatestFiftyEntriesAreKept() {
        let items = (0 ..< 60).map { _ in LeoSidebarItemID.terminal(UUID()) }
        let history = items.reduce(LeoNavigationHistory()) { $0.visiting($1) }
        #expect(history.back + [history.current].compactMap { $0 } == Array(items.suffix(LeoNavigationHistory.limit)))
        #expect(LeoNavigationHistory.limit == 50)
    }

    @Test func pruningMergesTheNeighboursLeftBehind() {
        let history = visited(a, b, a, c).pruned { $0 == b }
        #expect(history.back == [a])
        #expect(history.current == c)
    }

    @Test func pruningTheCurrentEntryMakesBackLandOnTheOneBeforeIt() {
        let history = visited(a, b, c).pruned { $0 == c }
        #expect(history.current == nil)
        #expect(history.nearest(.back) { _ in true } == b)
        #expect(history.goingBack(to: b).current == b)
    }

    @Test func pruningBetweenTwoEqualEntriesLeavesOneBehind() {
        let history = visited(a, b, a).goingBack(to: b).pruned { $0 == b }
        #expect(history.back == [a])
        #expect(history.forward.isEmpty, "nothing forward that Back would repeat")
    }

    @Test func passingOverReplacesTheCurrentEntry() {
        let history = visited(a, b).visiting(c, passingOverCurrent: true)
        #expect(history.back == [a])
        #expect(history.current == c)
    }

    @Test func passingBackOntoThePreviousEntryLeavesOneCopy() {
        let history = visited(a, b).visiting(a, passingOverCurrent: true)
        #expect(history.back.isEmpty)
        #expect(history.current == a)
    }

    @Test func replacingAnEntryCarriesItOver() {
        let history = visited(a, b).replacing(a, with: c)
        #expect(history.back == [c])
        #expect(history.current == b)
    }
}
