import Foundation
import LeoKit

/// The macOS banner for a chat message from an agent: "agent · host" with the
/// message's first line. It travels through the same `LeoNotificationPosting`
/// as the attention banners and differs only in identity and click routing.
enum LeoChatNotification {
    static let identifierPrefix = "studio.blackpaw.leo.chat."
    private static let hostKey = "leoChatHost"
    private static let agentKey = "leoChatAgent"

    static func make(
        for agent: LeoAgentID, displayName: String?, messageID: String, line: String
    ) -> LeoAttentionNotification {
        LeoAttentionNotification(
            identifier: "\(identifierPrefix)\(identifierHostKey(agent.host)).\(agent.name).\(messageID)",
            title: "\(displayName ?? agent.name) · \(agent.host.displayName)",
            body: line,
            userInfo: [hostKey: encode(agent.host), agentKey: agent.name])
    }

    /// The agent whose chat a clicked notification opens, or nil when it isn't a chat one.
    static func agent(fromUserInfo userInfo: [AnyHashable: Any]) -> LeoAgentID? {
        guard let host = userInfo[hostKey] as? String, let name = userInfo[agentKey] as? String else { return nil }
        return LeoAgentID(host: host.isEmpty ? .local : .remote(host), name: name)
    }

    private static func encode(_ host: LeoHostID) -> String {
        switch host {
        case .local: ""
        case .remote(let name): name
        }
    }

    private static func identifierHostKey(_ host: LeoHostID) -> String {
        switch host {
        case .local: "local"
        case .remote(let name): "remote.\(name)"
        }
    }
}

extension LeoAttentionNotification {
    /// A notification with content already worked out (the chat banners).
    init(identifier: String, title: String, body: String, userInfo: [String: String]) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.userInfo = userInfo
    }
}

/// Which of the app's notifications a delivery is, for `willPresent`.
enum LeoNotificationKind: Equatable {
    /// Attention and chat banners: routed to a toast or a banner when posted.
    case routed
    /// Leo's other banners (browser handoff, task finish): no toast path, always shown.
    case unrouted
    /// Not ours.
    case other

    private static let unroutedPrefixes = ["handoff.", "task."]

    init(identifier: String, userInfo: [AnyHashable: Any]) {
        if identifier.hasPrefix(LeoChatNotification.identifierPrefix) {
            self = .routed
        } else if identifier.hasPrefix(LeoAttentionNotification.identifierPrefix) {
            let rest = identifier.dropFirst(LeoAttentionNotification.identifierPrefix.count)
            self = Self.unroutedPrefixes.contains { rest.hasPrefix($0) } ? .unrouted : .routed
        } else if LeoAttentionNotification.agent(fromUserInfo: userInfo) != nil {
            self = .unrouted
        } else {
            self = .other
        }
    }
}
