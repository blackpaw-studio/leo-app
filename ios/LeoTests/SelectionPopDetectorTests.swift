import Testing

@testable import Leo

struct SelectionPopDetectorTests {
    private func shown() -> SelectionPopDetector {
        var detector = SelectionPopDetector()
        _ = detector.evaluate(isSecondaryOnStack: true, hasSelection: true, transitionsInFlight: 0)
        return detector
    }

    @Test func backFromAShownSecondaryIsAPop() {
        var detector = shown()
        #expect(detector.evaluate(isSecondaryOnStack: false, hasSelection: true, transitionsInFlight: 0) == .popped)
    }

    @Test func aCancelledSwipeLeavesTheSecondaryOnTheStack() {
        var detector = shown()
        #expect(detector.evaluate(isSecondaryOnStack: true, hasSelection: true, transitionsInFlight: 0) == .stillShown)
    }

    @Test func aStackMissingTheNewSecondaryMidSwapIsNotAPop() {
        var detector = shown()
        detector.secondaryReplaced()
        let verdict = detector.evaluate(isSecondaryOnStack: false, hasSelection: true, transitionsInFlight: 0)
        #expect(verdict == .suppressed(reason: "secondaryNotYetShown"))
    }

    @Test func aSwapThatNeverShownTheSecondaryStaysSuppressedUntilItIs() {
        var detector = SelectionPopDetector()
        #expect(detector.evaluate(isSecondaryOnStack: false, hasSelection: true, transitionsInFlight: 0) != .popped)
        _ = detector.evaluate(isSecondaryOnStack: true, hasSelection: true, transitionsInFlight: 0)
        #expect(detector.evaluate(isSecondaryOnStack: false, hasSelection: true, transitionsInFlight: 0) == .popped)
    }

    @Test func aSizeTransitionIsNeverAPop() {
        var detector = shown()
        let verdict = detector.evaluate(isSecondaryOnStack: false, hasSelection: true, transitionsInFlight: 1)
        #expect(verdict == .suppressed(reason: "sizeTransition"))
    }

    @Test func nothingSelectedIsNotApplicable() {
        var detector = shown()
        let verdict = detector.evaluate(isSecondaryOnStack: false, hasSelection: false, transitionsInFlight: 0)
        #expect(verdict == .notApplicable)
    }
}
