import Foundation

/// The words the agent-control UI shares across Mac and iOS (B-262, B-496).
public enum LeoControlCopy {
    /// Shown when the daemon refuses the token for the control routes.
    public static let deniedMessage = "This host's token can't control agents (operator access required)."

    public static let clearCancelTitle = "Cancel"
    public static let clearConfirmTitle = "Clear"

    public static func clearTitle(agent: String) -> String { "Clear \(agent)’s conversation?" }
    public static let clearDetail = "This ends the current conversation and starts a fresh one. It can’t be undone."

    public static let busyMessage = "Another action is running. Try again when it finishes."

    /// What the daemon reported about a message: handed over, or queued.
    public static func notice(for delivery: LeoMessageDelivery) -> String {
        switch delivery {
        case .delivered: "Sent."
        case .queued: "Queued. The agent will get it when it can."
        }
    }

    /// What a verb that returns no body reports once the daemon took it.
    public static func completedNotice(_ verb: LeoControlVerb) -> String {
        switch verb {
        case .message: "Sent."
        case .interrupt: "Interrupt requested."
        case .compact: "Compact requested."
        case .clear: "Clear requested."
        }
    }
}
