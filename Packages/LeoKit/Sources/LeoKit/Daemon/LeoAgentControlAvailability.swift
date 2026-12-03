import Foundation

/// What Interrupt, Compact and Clear may do for one agent (B-262, B-496).
/// Pure: the daemon must advertise `agent_control` (never invent a
/// capability), the token must not have been refused, and the agent must be
/// running and not moved away. One action at a time.
public struct LeoAgentControlAvailability: Equatable, Sendable {
    public let canInterrupt: Bool
    public let canCompact: Bool
    public let canClear: Bool
    public let canMessage: Bool

    public static let none = Self(canInterrupt: false, canCompact: false, canClear: false, canMessage: false)

    /// A nil `status` means no agent is selected.
    public init(
        features: LeoDaemonFeatures, isDenied: Bool, status: LeoAgentStatus?, activity: LeoActivity,
        isMoved: Bool, inFlight: LeoControlVerb?
    ) {
        guard features.contains(.agentControl), !isDenied, !isMoved, status == .running else {
            self = .none
            return
        }
        let idle = inFlight == nil
        // Interrupt stops work in progress: an idle agent has none. An unknown
        // activity (a daemon without activity data) counts as working.
        self.init(canInterrupt: idle && activity != .idle, canCompact: idle, canClear: idle, canMessage: idle)
    }

    private init(canInterrupt: Bool, canCompact: Bool, canClear: Bool, canMessage: Bool) {
        self.canInterrupt = canInterrupt
        self.canCompact = canCompact
        self.canClear = canClear
        self.canMessage = canMessage
    }
}
