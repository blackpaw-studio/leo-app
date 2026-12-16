import LeoKit

/// A section of one machine, as the user-facing reveal state names it.
struct LeoSectionKey: Hashable {
    let host: LeoHostID
    /// The sidebar's section id (`section:<uuid>`).
    let sectionID: String
}

/// What per-section Hide Stopped keeps shown: the selected agent, agents with
/// unread chat, and the sections whose stopped agents the user revealed.
struct LeoStoppedVisibility: Equatable {
    var selected: LeoAgentRow.ID?
    var unread: Set<LeoAgentRow.ID> = []
    var revealed: Set<LeoSectionKey> = []

    static let none = LeoStoppedVisibility(selected: nil)
}

/// The dim row that ends a section hiding stopped agents.
struct LeoStoppedRow: Equatable {
    /// How many stopped agents the section holds, apart from the selected one.
    let count: Int
    /// They are showing: the row offers to hide them again.
    let isRevealed: Bool
}

extension LeoSidebarLayout {
    /// The rows a section shows, and its "N stopped" row. Stopped is the
    /// resolved Stopped tier, moved agents included; Needs You agents are
    /// already out of the section.
    static func hidingStopped(
        _ members: [LeoAgentRow], in section: LeoAgentSection, host: LeoHostID, visibility: LeoStoppedVisibility
    ) -> (rows: [LeoAgentRow], stoppedRow: LeoStoppedRow?) {
        guard section.hidesStopped else { return (members, nil) }
        let ids = members.map(\.id)
        let stopped = Set(members.filter { sortStatus(of: $0) == .stopped }.map(\.id))
        let kept = visibility.unread.union(visibility.selected.map { [$0] } ?? [])
        // The count is what the row names: every stopped agent but the selected or unread ones.
        let hiding = LeoSectionStoppedFilter.split(members: ids, isStopped: stopped.contains, keep: kept)
        guard hiding.hiddenCount > 0 else { return (members, nil) }
        let isRevealed = visibility.revealed.contains(LeoSectionKey(host: host, sectionID: userSectionID(section.id)))
        let shown = Set(isRevealed ? ids : hiding.shown)
        return (members.filter { shown.contains($0.id) }, LeoStoppedRow(count: hiding.hiddenCount, isRevealed: isRevealed))
    }
}
