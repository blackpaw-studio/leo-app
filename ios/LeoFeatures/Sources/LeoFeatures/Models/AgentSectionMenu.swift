import Foundation
import LeoKit

/// The section entries of an agent's long-press menu: "Move to Section ▸" and
/// "Remove from Section". Pure, so the policy is testable without UIKit.
public struct AgentSectionMenu: Equatable, Sendable {
    public struct Choice: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        /// The agent is in this section already.
        public let isCurrent: Bool
    }

    /// Every section, in stored order. Empty when the daemon has no layout.
    public let choices: [Choice]
    public let offersRemove: Bool

    public var isEmpty: Bool { choices.isEmpty }

    /// `agent` is nil when the daemon no longer reports it. A nil `layout` is
    /// a daemon without sections: no menu. A disconnected daemon can't take a
    /// write, and the layout shown may be stale: no menu either.
    public init(agent: Agent?, layout: LeoSectionLayout?, isConnected: Bool) {
        guard let agent, agent.canMove, let layout, isConnected else {
            choices = []
            offersRemove = false
            return
        }
        let current = layout.section(containing: agent.name)?.id
        choices = layout.sections.map { Choice(id: $0.id, name: $0.name, isCurrent: $0.id == current) }
        offersRemove = current != nil
    }
}

extension Agent {
    /// Up to two letters for a tile with no emoji: the first of each of the
    /// first two words of the name.
    public var initials: String {
        let words = displayName.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let letters = words.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
        return letters.isEmpty ? "?" : letters
    }
}
