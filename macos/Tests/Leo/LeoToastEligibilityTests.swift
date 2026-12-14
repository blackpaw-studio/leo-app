import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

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

/// Presence is claimed only where Leo can also alert: a host the coordinator
/// would drop (no live feed) must not mute the phone.
@MainActor struct LeoPresenceHostSetTests {
    private let mars = LeoHostID.remote("mars")
    private let venus = LeoHostID.remote("venus")

    @Test func aHostNeedsBothABoundClientAndALiveFeed() {
        let hosts = LeoRuntime.presenceHostSet(
            machines: [.local, mars, venus],
            hasClient: { $0 != self.venus },
            isLive: { $0 != self.mars })
        #expect(hosts == [.local])
    }

    @Test func everyHostWithBothIsIncluded() {
        let hosts = LeoRuntime.presenceHostSet(machines: [.local, mars], hasClient: { _ in true }, isLive: { _ in true })
        #expect(hosts == [.local, mars])
    }
}
