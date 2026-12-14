import Combine
import Foundation
import LeoKit

/// Backs Settings ▸ Notifications: the Mac alerts switch, the macOS permission
/// row and the phone-push status. The status comes from the presence controller;
/// the switch goes through the attention controller, which owns the defaults key.
@MainActor final class LeoNotificationsSettingsModel: ObservableObject {
    @Published private(set) var status = LeoPresenceStatus.initial
    @Published private(set) var isOn: Bool
    /// True while macOS' permission prompt may be on screen.
    @Published private(set) var isRequesting = false

    private let attention: LeoAttentionController
    private let refreshPermission: () -> Void
    private let reprobe: () -> Void
    private let openURL: (URL) -> Void
    private let bundleIdentifier: String?
    private var subscription: AnyCancellable?

    init(
        attention: LeoAttentionController, status: AnyPublisher<LeoPresenceStatus, Never>,
        refreshPermission: @escaping () -> Void, reprobe: @escaping () -> Void = {}, openURL: @escaping (URL) -> Void, bundleIdentifier: String?
    ) {
        self.attention = attention
        self.refreshPermission = refreshPermission
        self.reprobe = reprobe
        self.openURL = openURL
        self.bundleIdentifier = bundleIdentifier
        isOn = attention.isEnabled
        subscription = status.sink { [weak self] next in
            guard let self else { return }
            self.status = next
            // The prompt is still open: the switch shows the optimistic value until it answers.
            if !self.isRequesting { self.isOn = self.attention.isEnabled }
        }
    }

    var headline: String { LeoPresenceStatusText.headline(status) }
    var hostRows: [LeoPresenceHostRow] { LeoPresenceStatusText.hostRows(status) }
    var permissionText: String { LeoPresenceStatusText.permissionText(status.permission) }
    var showsOpenSettings: Bool { LeoPresenceStatusText.showsOpenSettings(status.permission) }

    /// The pane came on screen: re-read what System Settings and the daemons may have changed meanwhile.
    func paneAppeared() {
        refreshPermission()
        reprobe()
    }

    /// On asks macOS for permission and sticks only if it is granted; a denial
    /// springs the switch back and the permission row shows the fix.
    func setEnabled(_ enabled: Bool) async {
        guard !isRequesting else { return }
        guard enabled else {
            attention.disable()
            isOn = false
            return
        }
        isRequesting = true
        isOn = true
        isOn = await attention.enable()
        isRequesting = false
        refreshPermission()
    }

    /// Deep-links to Leo's entry in System Settings ▸ Notifications. A debug
    /// build has another bundle id than the release one, so the entry differs.
    func openSystemSettings() {
        var link = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        if let bundleIdentifier { link += "?id=\(bundleIdentifier)" }
        if let url = URL(string: link) { openURL(url) }
    }
}
