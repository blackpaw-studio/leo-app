import LeoKit

/// What the Inbox detail shows above an ask's controls. An approvable
/// denied action must show what Approve permits (its reason and its full tool
/// input), never only the one-line message text.
enum LeoInboxAskBody: Equatable {
    case questions
    case deniedAction(LeoDeniedActionCard)
    case text(String)

    static func of(_ message: LeoChatMessage) -> LeoInboxAskBody {
        if message.input?.kind == .questions { return .questions }
        if let card = LeoDeniedActionCard(message: message) { return .deniedAction(card) }
        return .text(message.displayText)
    }
}
