import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Notifications pane's toggle path: turning alerts on asks macOS, a denial
/// springs the switch back, and System Settings is offered only where it helps.
@MainActor struct LeoNotificationsSettingsModelTests {
    private let statuses = CurrentValueSubject<LeoPresenceStatus, Never>(.initial)
    private let center: SpyCenter
    private let attention: LeoAttentionController
    private let model: LeoNotificationsSettingsModel
    private let opened = OpenedURLs()

    private final class OpenedURLs { var urls: [URL] = [] }

    @MainActor private final class SpyCenter: LeoNotificationPosting {
        let granted: Bool
        init(granted: Bool) { self.granted = granted }
        func requestAlertAuthorization() async -> Bool { granted }
        func post(_ notification: LeoAttentionNotification) async {}
    }

    init(granted: Bool = true, bundleID: String? = "studio.blackpaw.leo") {
        let center = SpyCenter(granted: granted)
        let statuses = statuses
        let attention = LeoAttentionController(center: center, defaults: LeoInMemoryDefaults(), isLive: { _ in true })
        let opened = opened
        self.center = center
        self.attention = attention
        model = LeoNotificationsSettingsModel(
            attention: attention, status: statuses.eraseToAnyPublisher(),
            // What the presence controller does after the prompt: re-read the system permission.
            refreshPermission: {
                var next = statuses.value
                next.isToggleOn = attention.isEnabled
                next.permission = granted ? .allowed : .notAllowed
                statuses.send(next)
            },
            openURL: { opened.urls.append($0) }, bundleIdentifier: bundleID)
    }

    @Test func theModelAsksForAFreshLookWhenThePaneAppears() {
        var looks = 0
        let model = LeoNotificationsSettingsModel(
            attention: attention, status: statuses.eraseToAnyPublisher(), refreshPermission: { looks += 1 },
            reprobe: { looks += 10 }, openURL: { _ in }, bundleIdentifier: nil)
        model.paneAppeared()
        #expect(looks == 11)
    }

    @Test func turningOnWhenGrantedSticksAndShowsAllowed() async {
        await model.setEnabled(true)
        #expect(model.isOn)
        #expect(attention.isEnabled)
        #expect(model.status.permission == .allowed)
        #expect(!model.showsOpenSettings)
        #expect(!model.isRequesting)
    }

    @Test func turningOnWhenDeniedSpringsBackAndOffersSystemSettings() async {
        let denied = LeoNotificationsSettingsModelTests(granted: false)
        await denied.model.setEnabled(true)
        #expect(!denied.model.isOn)
        #expect(!denied.attention.isEnabled)
        #expect(denied.model.status.permission == .notAllowed)
        #expect(denied.model.permissionText == "Not allowed")
        #expect(denied.model.showsOpenSettings)
    }

    @Test func turningOffDisablesAlerts() async {
        await model.setEnabled(true)
        await model.setEnabled(false)
        #expect(!model.isOn)
        #expect(!attention.isEnabled)
    }

    @Test func notAskedYetOffersNoButton() {
        statuses.send(LeoPresenceStatus(
            isToggleOn: false, permission: .notAsked, isAway: false, connected: [.local], claimed: [], unsupported: []))
        #expect(model.permissionText == "Not asked yet")
        #expect(!model.showsOpenSettings)
    }

    @Test func aStatusFromPresenceReachesTheModel() {
        statuses.send(LeoPresenceStatus(
            isToggleOn: true, permission: .alertsOff, isAway: false, connected: [.local], claimed: [], unsupported: []))
        #expect(model.permissionText == "Alerts turned off in System Settings")
        #expect(model.showsOpenSettings)
        #expect(model.headline == "Not held: macOS isn't allowing Leo's notifications")
    }

    @Test func systemSettingsOpensLeosEntryByBundleID() {
        model.openSystemSettings()
        #expect(opened.urls.map(\.absoluteString) == [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=studio.blackpaw.leo"
        ])
    }

    @Test func systemSettingsWithoutABundleIDOpensThePlainPane() {
        let bare = LeoNotificationsSettingsModelTests(bundleID: nil)
        bare.model.openSystemSettings()
        #expect(bare.opened.urls.map(\.absoluteString) == ["x-apple.systempreferences:com.apple.Notifications-Settings.extension"])
    }
}
