import AppKit
import Testing

@testable import Ghostty

/// A toast is shown only in the key window when that is a Leo window on screen;
/// anything else (Settings key, minimized or covered window) routes to a banner.
struct LeoToastEligibilityTests {
    @Test func aVisibleKeyLeoWindowCanShowAToast() {
        #expect(LeoToastEligibility.canShowToast(keyWindowIsLeo: true, occlusionState: [.visible]))
    }

    @Test func aKeyLeoWindowThatIsOccludedOrMinimizedCannot() {
        #expect(!LeoToastEligibility.canShowToast(keyWindowIsLeo: true, occlusionState: []))
    }

    @Test func aKeyWindowThatIsNotLeoCannot() {
        #expect(!LeoToastEligibility.canShowToast(keyWindowIsLeo: false, occlusionState: [.visible]))
    }

    @Test func noKeyWindowCannot() {
        #expect(!LeoToastEligibility.canShowToast(keyWindow: nil, isLeoWindow: { _ in true }))
    }
}
