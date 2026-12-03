import Foundation

/// Which Agents list items one snapshot redraws in place and which it
/// rebuilds. An item must never be both: its cell kind (row, tile, chip, …) can
/// differ between the two, and a reconfigure cannot change it.
public enum AgentsItemRefresh {
    public struct Plan: Equatable, Sendable {
        /// Dequeued again: the item crossed between sections of different cell kinds.
        public let reload: Set<AgentRef>
        /// Redrawn in its current cell.
        public let reconfigure: Set<AgentRef>
    }

    // swiftlint:disable function_parameter_count
    /// `rowTilesChanged`: whether any row now shows an emoji tile, which
    /// resizes every row's image. `alsoReloaded` holds the items of sections
    /// the caller reloads whole.
    public static func plan(
        previous: [AgentRef: Agent], current: [AgentRef: Agent],
        previousKinds: [AgentRef: AgentsCellKind], currentKinds: [AgentRef: AgentsCellKind],
        rowTilesChanged: Bool, runningTasks: Set<AgentRef>, alsoReloaded: Set<AgentRef>
    ) -> Plan {
        let crossed = Set(current.keys.filter { previous[$0] != nil && previousKinds[$0] != currentKinds[$0] })
        let changed = Set(current.filter { previous[$0.key] != $0.value }.keys)
        let redraw = rowTilesChanged ? Set(current.keys) : changed.union(runningTasks.intersection(current.keys))
        return Plan(reload: crossed, reconfigure: redraw.subtracting(crossed).subtracting(alsoReloaded))
    }
    // swiftlint:enable function_parameter_count
}
