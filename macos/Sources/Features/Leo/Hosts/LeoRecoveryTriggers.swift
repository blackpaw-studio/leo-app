import AppKit
import Foundation
import Network

/// Why the app thinks a remote machine's link may have changed.
enum LeoRecoveryTrigger: Equatable, Sendable {
    case wake
    case pathChange
    case activation
    case unlock

    /// The user may have just come back to Leo.
    var isUserReturning: Bool { self == .activation || self == .unlock }
}

/// Whether the user is at Leo, which an ssh signature prompt likely needs:
/// the 1Password agent appears to hold its prompt while Leo is in the
/// background. Both answers are read live, never tracked from notifications,
/// so a missed one can't leave a stale answer.
struct LeoUserAttention: Sendable {
    let isAppActive: @MainActor @Sendable () -> Bool
    let isScreenLocked: @MainActor @Sendable () -> Bool

    @MainActor var isUserPresent: Bool { isAppActive() && !isScreenLocked() }

    static let system = LeoUserAttention(
        isAppActive: { NSApplication.shared.isActive },
        isScreenLocked: { LeoSystemPresenceSources.isSessionLocked() }
    )
}

/// Reports `LeoRecoveryTrigger`s to the registry. The returned token scopes
/// the observation: dropping it stops the reports.
protocol LeoRecoveryTriggerSource: Sendable {
    func start(_ fire: @escaping @Sendable (LeoRecoveryTrigger) -> Void) -> AnyObject
}

/// What the network looks like: whether it can reach out at all, and over
/// which interfaces.
struct LeoNetworkPathSnapshot: Equatable, Sendable {
    let isSatisfied: Bool
    let interfaces: Set<String>

    /// True when `previous` was a different network. The first snapshot a
    /// monitor reports is a baseline, never a change.
    func isMeaningfulChange(from previous: Self?) -> Bool {
        guard let previous else { return false }
        return previous.isSatisfied != isSatisfied || previous.interfaces != interfaces
    }
}

protocol LeoNetworkPathMonitoring: Sendable {
    func start(_ update: @escaping @Sendable (LeoNetworkPathSnapshot) -> Void) -> AnyObject
}

/// `NWPathMonitor` as a `LeoNetworkPathMonitoring`.
struct LeoNWPathMonitoring: LeoNetworkPathMonitoring {
    func start(_ update: @escaping @Sendable (LeoNetworkPathSnapshot) -> Void) -> AnyObject {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            update(LeoNetworkPathSnapshot(
                isSatisfied: path.status == .satisfied, interfaces: Set(path.availableInterfaces.map(\.name))
            ))
        }
        monitor.start(queue: DispatchQueue(label: "studio.blackpaw.leo.network-path"))
        return LeoPathMonitorToken(monitor: monitor)
    }
}

private final class LeoPathMonitorToken {
    private let monitor: NWPathMonitor
    init(monitor: NWPathMonitor) { self.monitor = monitor }
    deinit { monitor.cancel() }
}

/// System wake, app activation, screen unlock and (when given a monitor) a
/// meaningful network change. Observers use `queue: nil` and hop to the caller, never
/// `queue: .main` (see the quit-deadlock notes).
struct LeoSystemRecoveryTriggers: LeoRecoveryTriggerSource {
    let wakeCenter: NotificationCenter
    let activationCenter: NotificationCenter
    let unlockCenter: NotificationCenter
    let pathMonitor: (any LeoNetworkPathMonitoring)?

    init(
        wakeCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        activationCenter: NotificationCenter = .default,
        unlockCenter: NotificationCenter = DistributedNotificationCenter.default(),
        pathMonitor: (any LeoNetworkPathMonitoring)? = nil
    ) {
        self.wakeCenter = wakeCenter
        self.activationCenter = activationCenter
        self.unlockCenter = unlockCenter
        self.pathMonitor = pathMonitor
    }

    func start(_ fire: @escaping @Sendable (LeoRecoveryTrigger) -> Void) -> AnyObject {
        var tokens: [AnyObject] = [
            LeoNotificationObservation(center: wakeCenter, name: NSWorkspace.didWakeNotification) { fire(.wake) },
            LeoNotificationObservation(center: activationCenter, name: NSApplication.didBecomeActiveNotification) { fire(.activation) },
            LeoNotificationObservation(center: unlockCenter, name: LeoSystemPresenceSources.screenUnlockedNotification) { fire(.unlock) },
        ]
        if let pathMonitor {
            let last = LeoLastPath()
            tokens.append(pathMonitor.start { snapshot in
                if last.replace(with: snapshot).map(snapshot.isMeaningfulChange) ?? false { fire(.pathChange) }
            })
        }
        return tokens as NSArray
    }
}

private final class LeoLastPath: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: LeoNetworkPathSnapshot?

    /// Stores `new`; returns what it replaced, wrapped so a first snapshot
    /// is `.some(nil)`.
    func replace(with new: LeoNetworkPathSnapshot) -> LeoNetworkPathSnapshot?? {
        lock.withLock {
            defer { snapshot = new }
            return .some(snapshot)
        }
    }
}
