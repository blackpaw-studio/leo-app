import Testing

@testable import Ghostty
@testable import LeoKit

/// The Focus card's task bar fills with the task's progress and draws nothing
/// for an indeterminate or failed one.
struct LeoFocusCardTests {
    @Test func theBarFillsWithTheTasksFraction() {
        #expect(LeoFocusCardView.fraction(.progress(fraction: 0.62)) == 0.62)
        #expect(LeoFocusCardView.fraction(.stalled(fraction: 0.4)) == 0.4)
    }

    @Test func theBarIsClampedToTheTrack() {
        #expect(LeoFocusCardView.fraction(.progress(fraction: 1.4)) == 1)
        #expect(LeoFocusCardView.fraction(.progress(fraction: -0.2)) == 0)
    }

    @Test func noBarForNoTaskAnIndeterminateOneOrAFailure() {
        #expect(LeoFocusCardView.fraction(nil) == nil)
        #expect(LeoFocusCardView.fraction(.progress(fraction: nil)) == nil)
        #expect(LeoFocusCardView.fraction(.stalled(fraction: nil)) == nil)
        #expect(LeoFocusCardView.fraction(.failed) == nil)
    }
}
