import Foundation
import LeoKit

/// The newest version whose What's New has been handled on this Mac.
struct LeoWhatsNewStore {
    static let lastSeenKey = "leo.whatsNew.lastSeenVersion"

    let defaults: UserDefaults

    var lastSeen: LeoAppVersion? {
        defaults.string(forKey: Self.lastSeenKey).flatMap(LeoAppVersion.init)
    }

    func record(_ version: LeoAppVersion) {
        defaults.set(version.description, forKey: Self.lastSeenKey)
    }
}

enum LeoWhatsNewVersion {
    /// The running app's version. A Debug build reports 0.1, so `LEO_APP_VERSION_OVERRIDE`
    /// stands in for a release number there; it is compiled out of release builds.
    static func current(info: [String: Any]?, environment: [String: String]) -> LeoAppVersion? {
        #if DEBUG
        if let override = environment["LEO_APP_VERSION_OVERRIDE"], let version = LeoAppVersion(override) { return version }
        #endif
        return (info?["CFBundleShortVersionString"] as? String).flatMap(LeoAppVersion.init)
    }
}
