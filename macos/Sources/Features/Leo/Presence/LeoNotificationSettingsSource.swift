import LeoKit
import UserNotifications

/// How the system treats Leo's alerts. Presence is claimed only while it
/// allows them: with alerts off the Mac shows nothing, so the phone must keep
/// buzzing.
protocol LeoNotificationSettingsSource: Sendable {
    func alertPermission() async -> LeoAlertPermission
}

struct LeoUserNotificationSettings: LeoNotificationSettingsSource {
    func alertPermission() async -> LeoAlertPermission {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return Self.permission(status: settings.authorizationStatus, alert: settings.alertSetting)
    }

    /// Provisional counts as authorized. An authorized app whose alert style
    /// is off in System Settings gets its own state, because the fix differs.
    static func permission(status: UNAuthorizationStatus, alert: UNNotificationSetting) -> LeoAlertPermission {
        switch status {
        case .authorized, .provisional: alert == .enabled ? .allowed : .alertsOff
        case .denied: .notAllowed
        case .notDetermined: .notAsked
        @unknown default: .notAllowed
        }
    }
}
