import LeoKit

/// Up and Down through the sidebar when the list can't: the list's own arrow
/// keys step through tagged rows, and a tile agent has none.
enum LeoSidebarKeyStep {
    enum Direction: Equatable { case up, down }

    enum Outcome: Equatable {
        /// The list handles the key.
        case passThrough
        /// Select this item.
        case select(LeoSidebarItemID)
        /// Swallow the key: a tile agent at the end of the list has nothing to step to.
        case stay
    }

    static func outcome(
        from current: LeoSidebarItemID?, direction: Direction, items: [LeoSidebarItemID], tileAgents: Set<LeoAgentRow.ID>
    ) -> Outcome {
        guard let current, let index = items.firstIndex(of: current) else { return .passThrough }
        let neighborIndex = direction == .down ? index + 1 : index - 1
        let neighbor = items.indices.contains(neighborIndex) ? items[neighborIndex] : nil
        let isTile = { (item: LeoSidebarItemID?) in
            guard case .agent(let id)? = item else { return false }
            return tileAgents.contains(id)
        }
        guard isTile(current) || isTile(neighbor) else { return .passThrough }
        return neighbor.map(Outcome.select) ?? .stay
    }
}
