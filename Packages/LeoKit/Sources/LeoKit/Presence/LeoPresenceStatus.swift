import Foundation

/// How macOS currently treats Leo's notifications.
public enum LeoAlertPermission: Sendable, Equatable {
    case allowed
    case notAllowed
    case notAsked
    /// Authorized, but the alert style is switched off in System Settings.
    case alertsOff
}

/// A snapshot of why phone pushes are or aren't being held, for the
/// Notifications pane. Value type: the controller publishes a new one on every
/// change.
public struct LeoPresenceStatus: Sendable, Equatable {
    public var isToggleOn: Bool
    public var permission: LeoAlertPermission
    /// Alerts are on and allowed, but the Mac is idle, locked or asleep.
    public var isAway: Bool
    public var connected: [LeoHostID]
    /// Hosts whose last presence PUT succeeded.
    public var claimed: Set<LeoHostID>
    /// Hosts whose daemon has no presence routes.
    public var unsupported: Set<LeoHostID>

    public init(
        isToggleOn: Bool, permission: LeoAlertPermission, isAway: Bool, connected: [LeoHostID],
        claimed: Set<LeoHostID>, unsupported: Set<LeoHostID>
    ) {
        self.isToggleOn = isToggleOn
        self.permission = permission
        self.isAway = isAway
        self.connected = connected
        self.claimed = claimed
        self.unsupported = unsupported
    }

    /// Before anything is known: off, permission not read, nothing connected.
    public static let initial = LeoPresenceStatus(
        isToggleOn: false, permission: .notAsked, isAway: false, connected: [], claimed: [], unsupported: [])
}

public enum LeoPresenceHostState: Sendable, Equatable {
    case holding, ready, daemonTooOld
}

public struct LeoPresenceHostRow: Sendable, Equatable {
    public let host: LeoHostID
    public let name: String
    public let state: LeoPresenceHostState
}

/// Why phone pushes are or aren't held right now: one value per headline.
public enum LeoPresenceReason: Sendable, Equatable {
    case alertsOff, permissionMissing, noMachineConnected, noSupportingMachine, away, held
}

public enum LeoPresenceStatusText {
    /// The first reason that applies, in the order the spec lists them.
    public static func reason(_ status: LeoPresenceStatus) -> LeoPresenceReason {
        if !status.isToggleOn { return .alertsOff }
        if status.permission != .allowed { return .permissionMissing }
        if status.connected.isEmpty { return .noMachineConnected }
        if status.connected.allSatisfy(status.unsupported.contains) { return .noSupportingMachine }
        if status.isAway { return .away }
        return .held
    }

    public static func headline(_ status: LeoPresenceStatus) -> String {
        switch reason(status) {
        case .alertsOff: "Not held: Mac alerts are off"
        case .permissionMissing: "Not held: macOS isn't allowing Leo's notifications"
        case .noMachineConnected: "Not held: no machine connected"
        case .noSupportingMachine: "Not held: no machine supports it yet (needs leo 0.97.0)"
        case .away: "Paused: you're away (idle, locked, or asleep)"
        case .held: "Held while you're at this Mac"
        }
    }

    /// One row per connected machine, This Mac first, then by name.
    public static func hostRows(_ status: LeoPresenceStatus) -> [LeoPresenceHostRow] {
        status.connected
            .map { host in LeoPresenceHostRow(host: host, name: name(of: host), state: state(of: host, in: status)) }
            .sorted { lhs, rhs in
                if (lhs.host == .local) != (rhs.host == .local) { return lhs.host == .local }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    public static func text(for state: LeoPresenceHostState) -> String {
        switch state {
        case .holding: "holding"
        case .ready: "ready"
        case .daemonTooOld: "daemon too old, run `leo update`"
        }
    }

    public static func permissionText(_ permission: LeoAlertPermission) -> String {
        switch permission {
        case .allowed: "Allowed"
        case .notAllowed: "Not allowed"
        case .notAsked: "Not asked yet"
        case .alertsOff: "Alerts turned off in System Settings"
        }
    }

    /// "Not asked yet" gets no button: macOS lists Leo in System Settings only
    /// after Leo has asked.
    public static func showsOpenSettings(_ permission: LeoAlertPermission) -> Bool {
        permission == .notAllowed || permission == .alertsOff
    }

    private static func name(of host: LeoHostID) -> String {
        host == .local ? "This Mac" : host.displayName
    }

    private static func state(of host: LeoHostID, in status: LeoPresenceStatus) -> LeoPresenceHostState {
        if status.unsupported.contains(host) { return .daemonTooOld }
        return status.claimed.contains(host) ? .holding : .ready
    }
}
