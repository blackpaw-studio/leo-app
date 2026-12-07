import Foundation
import LeoKit

/// A machine that can't be reached, as the offline UI (mockup 08a) names it.
struct LeoOfflineHost: Equatable, Sendable {
    let machine: String
    /// When it was last connected; nil if it never was this session.
    let lastSeen: Date?
}

/// The offline UI's words. Ages come from `LeoChangesOffline.ageText`, so the toolbar,
/// the navigator and the Changes banner always agree; `now` is injected.
enum LeoOfflineText {
    /// The toolbar item: "Disconnected · hera unreachable · last seen 4 min ago".
    static func toolbar(_ host: LeoOfflineHost, now: Date) -> String {
        var text = "Disconnected \u{00B7} \(host.machine) unreachable"
        if let lastSeen = host.lastSeen {
            text += " \u{00B7} last seen \(LeoChangesOffline.ageText(capturedAt: lastSeen, now: now))"
        }
        return text
    }

    /// The workspace navigator's header note: "Cached 4 min ago".
    static func cached(_ host: LeoOfflineHost, now: Date) -> String {
        guard let lastSeen = host.lastSeen else { return "Cached" }
        return "Cached \(LeoChangesOffline.ageText(capturedAt: lastSeen, now: now))"
    }
}
