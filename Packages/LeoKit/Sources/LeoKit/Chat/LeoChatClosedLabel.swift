import Foundation

/// The one-line outcome under a closed ask or permission card (questions
/// cards have their own states).
public enum LeoChatClosedLabel {
    /// Nil while the card is open or when nothing settled it.
    public static func text(for message: LeoChatMessage) -> String? {
        if message.isAnsweredInTerminal { return String(localized: "Answered in terminal") }
        if message.state == "answered", let outcome = approvedOutcome(message.closedReason) { return outcome }
        if let summary = message.answerSummary { return String(localized: "Answered: \(summary)") }
        if message.state == "expired" { return String(localized: "Expired") }
        return nil
    }

    /// How an approved denied-action card ended (leo #380's `closed_reason`).
    private static func approvedOutcome(_ reason: String?) -> String? {
        switch reason {
        case "used": String(localized: "Allowed: ran once")
        case "revoked": String(localized: "Revoked")
        case "expired": String(localized: "Expired")
        default: nil
        }
    }
}
