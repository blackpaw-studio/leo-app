import Foundation

/// What a denied-action card shows: the classifier's reason and the full
/// tool input, which is exactly what Approve permits.
public struct LeoDeniedActionCard: Equatable, Sendable {
    public static let header = String(localized: "Auto mode blocked this")

    public let reason: String?
    /// `permission.summary` verbatim: never trimmed, reformatted or truncated.
    public let input: String

    /// Nil unless `message` is a denied permission card.
    public init?(message: LeoChatMessage) {
        guard message.isDeniedAction, let permission = message.permission else { return nil }
        reason = permission.reason
        input = permission.summary
    }
}
