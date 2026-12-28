import AppKit
import CoreGraphics

/// The system facts presence depends on. A protocol so the controller can be
/// driven by a fake.
@MainActor
protocol LeoPresenceSystem: AnyObject {
    /// Seconds since the last keyboard, mouse or trackpad event in any app.
    func idleSeconds() -> TimeInterval
    var isScreenLocked: Bool { get }
    /// Calls `changed` after a lock, unlock, sleep or wake. Keep the returned
    /// token to stay subscribed.
    func observe(_ changed: @escaping @MainActor (LeoPresenceSystemEvent) -> Void) -> AnyObject
}

enum LeoPresenceSystemEvent: Equatable {
    /// `willSleep` also covers the display sleeping; `didWake` its waking.
    case locked, unlocked, willSleep, didWake
}

/// Production sources. Observers hop asynchronously onto the main actor;
/// nothing runs synchronously on `queue: .main` (quit-deadlock lesson).
@MainActor
final class LeoSystemPresenceSources: LeoPresenceSystem {
    private static let anyInput = CGEventType(rawValue: ~0)!
    private nonisolated static let lockedKey = "CGSSessionScreenIsLocked"
    nonisolated static let screenUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    /// The session's lock state now; unlocked if the (undocumented) key is absent.
    nonisolated static func isSessionLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (session?[lockedKey] as? Bool) ?? false
    }

    /// Read once at launch; the distributed notifications keep it right
    /// afterwards.
    private(set) var isScreenLocked: Bool

    /// Stateless to build, so usable as a default argument anywhere.
    nonisolated init() {
        isScreenLocked = Self.isSessionLocked()
    }

    func idleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInput)
    }

    func observe(_ changed: @escaping @MainActor (LeoPresenceSystemEvent) -> Void) -> AnyObject {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let observation = LeoPresenceObservation()
        let sources: [(NotificationCenter, Notification.Name, LeoPresenceSystemEvent)] = [
            (distributed, Notification.Name("com.apple.screenIsLocked"), .locked),
            (distributed, Self.screenUnlockedNotification, .unlocked),
            (workspace, NSWorkspace.willSleepNotification, .willSleep),
            (workspace, NSWorkspace.didWakeNotification, .didWake),
            (workspace, NSWorkspace.screensDidSleepNotification, .willSleep),
            (workspace, NSWorkspace.screensDidWakeNotification, .didWake),
        ]
        for (center, name, event) in sources {
            let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in
                    self?.record(event)
                    changed(event)
                }
            }
            observation.add(center: center, token: token)
        }
        return observation
    }

    private func record(_ event: LeoPresenceSystemEvent) {
        switch event {
        case .locked: isScreenLocked = true
        case .unlocked: isScreenLocked = false
        case .willSleep, .didWake: break
        }
    }
}

/// Removes its observers when released.
final class LeoPresenceObservation {
    private var entries: [(NotificationCenter, NSObjectProtocol)] = []

    func add(center: NotificationCenter, token: NSObjectProtocol) { entries.append((center, token)) }

    deinit { for (center, token) in entries { center.removeObserver(token) } }
}
