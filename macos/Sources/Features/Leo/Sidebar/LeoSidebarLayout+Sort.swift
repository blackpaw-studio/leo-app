import Foundation
import LeoKit

/// The sidebar's rows as `LeoAgentOrdering` reads them: the global Last
/// Activity sort and a user section's own sort (spec 2026-12-02-section-sort).
extension LeoSidebarLayout {
    /// A user section's members in its sort. Manual (and a mode this build
    /// doesn't know) keeps the stored order `members` arrives in.
    static func sortedMembers(_ members: [LeoAgentRow], by sort: LeoSectionSort) -> [LeoAgentRow] {
        LeoAgentOrdering.ordered(members, key: sectionSortKey, by: sort)
    }

    /// Today's global sort reads the raw name, and breaks a tie between
    /// agents of one name on different Machines by host: the host leads the
    /// key's own tie-break name.
    static func globalSortKey(_ row: LeoAgentRow) -> LeoAgentSortKey {
        LeoAgentSortKey(
            name: "\(row.host)\u{0}\(row.name)", displayName: row.name,
            lastActivity: row.metadata?.lastActiveAt, activeSince: row.metadata?.activeSince
        )
    }

    static func sectionSortKey(_ row: LeoAgentRow) -> LeoAgentSortKey {
        LeoAgentSortKey(
            name: row.name, displayName: row.displayName, lastActivity: row.metadata?.lastActiveAt, activeSince: row.metadata?.activeSince,
            status: sortStatus(of: row), spawnedAt: row.spawnedAt.flatMap(LeoTimestamp.parse)
        )
    }

    /// The row's place in the Status order, from the state it draws.
    private static func sortStatus(of row: LeoAgentRow) -> LeoAgentSortStatus {
        switch LeoAgentRowState(row: row, error: nil).state {
        case .needsYou, .error: .needsYou
        case .working, .compacting: .working
        case .stopped, .moved: .stopped
        case .done, .starting, .restoring, .unknown, .idle: .runningOrIdle
        }
    }
}
