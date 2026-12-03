import LeoKit

/// What an agent's "Move to Section" menu lists (row context menu and the
/// Agents menu share it): each section, New Section…, and Remove from Section
/// when the agent is in one. A host whose daemon has no layout keeps Pin/Unpin.
enum LeoSectionMenu {
    enum Item: Equatable {
        case section(id: String, name: String, isCurrent: Bool)
        case newSection
        case removeFromSection
        /// Only in a Focus section, on an agent that doesn't hold the card.
        case makeFocus
        case pin(isPinned: Bool)

        /// The agent's own section is checked and can't be chosen again.
        var isEnabled: Bool {
            if case .section(_, _, let isCurrent) = self { return !isCurrent }
            return true
        }
    }

    static func items(layout: LeoSectionLayout?, agent: String, isPinned: Bool) -> [Item] {
        guard let layout else { return [.pin(isPinned: isPinned)] }
        let current = layout.section(containing: agent)?.id
        let sections = layout.sections.map { Item.section(id: $0.id, name: $0.name, isCurrent: $0.id == current) }
        return sections + [.newSection] + (current == nil ? [] : [.removeFromSection]) + (canMakeFocus(layout: layout, agent: agent) ? [.makeFocus] : [])
    }

    /// True in a Focus section, for any member but the first of its stored
    /// order (the card's agent, while it isn't pulled into Needs You).
    static func canMakeFocus(layout: LeoSectionLayout?, agent: String) -> Bool {
        guard let section = layout?.section(containing: agent), section.style == .focus else { return false }
        return section.agents.first != agent
    }
}

/// What choosing a "Move to Section" item does; the row's menu and the
/// Agents menu each supply their own.
struct LeoSectionMenuActions {
    var move: (String) -> Void = { _ in }
    var create: () -> Void = {}
    var remove: () -> Void = {}
    var makeFocus: () -> Void = {}
    var togglePin: () -> Void = {}
}
