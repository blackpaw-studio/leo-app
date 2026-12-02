import LeoKit

/// The one `List` row a tiles section draws, as `scrollTo` addresses it.
struct LeoTilesRowID: Hashable {
    let host: LeoHostID
    let sectionID: String
}

/// What `scrollTo` must be given to reach an agent: its own row, or for a tile
/// (a view inside the section's single row) that row.
enum LeoSidebarScrollTarget {
    static func id(for row: LeoAgentRow, in section: LeoSidebarSection) -> AnyHashable {
        tilesRow(for: row, in: section).map(AnyHashable.init) ?? AnyHashable(LeoSidebarItemID.agent(row.id))
    }

    /// The tiles row holding `row`, or nil when it has a row of its own.
    /// `scrollTo` matches a view's id by type, so callers scroll with this
    /// or the agent's `LeoSidebarItemID`, never an `AnyHashable`.
    static func tilesRow(for row: LeoAgentRow, in section: LeoSidebarSection) -> LeoTilesRowID? {
        guard section.density == .tiles, !section.isCollapsed else { return nil }
        return LeoTilesRowID(host: row.host, sectionID: section.id)
    }
}
