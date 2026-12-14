import UserNotifications

/// Whether the system lets Leo show alerts. Presence is claimed only while it
/// does: with alerts off the Mac shows nothing, so the phone must keep buzzing.
protocol LeoNotificationSettingsSource: Sendable {
    func isAlertAuthorized() async -> Bool
}

struct LeoUserNotificationSettings: LeoNotificationSettingsSource {
    func isAlertAuthorized() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return Self.allowsAlerts(status: settings.authorizationStatus, alert: settings.alertSetting)
    }

    static func allowsAlerts(status: UNAuthorizationStatus, alert: UNNotificationSetting) -> Bool {
        status == .authorized && alert == .enabled
    }
}
