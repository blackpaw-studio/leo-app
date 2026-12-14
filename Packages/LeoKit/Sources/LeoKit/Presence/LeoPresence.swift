import Foundation

/// Timing constants for the Mac's presence signal to daemons.
public enum LeoPresencePolicy {
    /// No input for this long and the Mac stops claiming presence.
    public static let idleThreshold: TimeInterval = 120
    /// How often a present Mac re-announces itself to each host.
    public static let heartbeatInterval: TimeInterval = 60
    /// Lifetime of one announcement on the daemon; covers a missed heartbeat.
    public static let ttl: TimeInterval = 150
    /// While idle (and unlocked), how often to look for new input.
    public static let idlePollInterval: TimeInterval = 5
}

public struct LeoPresenceInputs: Sendable, Equatable {
    public var isToggleOn: Bool
    public var isScreenLocked: Bool
    public var isAsleep: Bool
    public var idleSeconds: TimeInterval

    public init(isToggleOn: Bool, isScreenLocked: Bool, isAsleep: Bool, idleSeconds: TimeInterval) {
        self.isToggleOn = isToggleOn
        self.isScreenLocked = isScreenLocked
        self.isAsleep = isAsleep
        self.idleSeconds = idleSeconds
    }
}

public enum LeoPresence {
    /// The Mac is present when notifications are on, the screen is unlocked
    /// and awake, and there was input within the idle threshold.
    public static func isPresent(_ inputs: LeoPresenceInputs) -> Bool {
        inputs.isToggleOn && !inputs.isScreenLocked && !inputs.isAsleep
            && inputs.idleSeconds < LeoPresencePolicy.idleThreshold
    }

    /// Seconds until the inputs should be sampled again. Nil when the state is
    /// event-driven (toggle off, locked, asleep): lock, wake and toggle changes
    /// trigger their own evaluation.
    public static func nextCheck(inputs: LeoPresenceInputs) -> TimeInterval? {
        guard inputs.isToggleOn, !inputs.isScreenLocked, !inputs.isAsleep else { return nil }
        if isPresent(inputs) {
            return max(LeoPresencePolicy.idleThreshold - inputs.idleSeconds, 0)
        }
        return LeoPresencePolicy.idlePollInterval
    }
}
