import Foundation

/// Which Agents list items one snapshot redraws in place and which it
/// rebuilds. An item must never be both: its cell kind (row or tile) can
/// differ between the two, and a reconfigure cannot change it.
public enum AgentsItemRefresh {
    public struct Plan: Equatable, Sendable {
        /// Dequeued again: the item crossed between a rows and a tiles section.
        public let reload: Set<AgentRef>
        /// Redrawn in its current cell.
        public let reconfigure: Set<AgentRef>
    }

    /// `rowTilesChanged`: whether any row now shows an emoji tile, which
    /// resizes every row's image. `alsoReloaded` holds the items of sections
    /// the caller reloads whole.
    public static func plan(
        previous: [AgentRef: Agent], current: [AgentRef: Agent], previousTiles: Set<AgentRef>, currentTiles: Set<AgentRef>,
        rowTilesChanged: Bool, runningTasks: Set<AgentRef>, alsoReloaded: Set<AgentRef>
    ) -> Plan {
        let crossed = Set(current.keys.filter { previous[$0] != nil && previousTiles.contains($0) != currentTiles.contains($0) })
        let changed = Set(current.filter { previous[$0.key] != $0.value }.keys)
        let redraw = rowTilesChanged ? Set(current.keys) : changed.union(runningTasks.intersection(current.keys))
        return Plan(reload: crossed, reconfigure: redraw.subtracting(crossed).subtracting(alsoReloaded))
    }
}
