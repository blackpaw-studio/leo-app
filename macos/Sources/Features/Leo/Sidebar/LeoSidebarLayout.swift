import Foundation
import LeoKit

/// B-010: how the sidebar arranges rows -- Needs You on top (agents asking
/// for input or errored), a Pinned section, then one section per status
/// (Running, Starting, Stopped, others) or, grouped by attention, Working /
/// Finished / Idle & Stopped; each in the chosen sort order, with collapsed
/// sections reduced to their header. Every agent is in exactly one section.
///
/// While the search filter is non-empty the arrangement is B-009's
/// instead: fuzzy-ranked matches grouped by status in rank order, nothing
/// collapsed and no Pinned section, so the first row shown is always the
/// best match that Return picks.
enum LeoSidebarLayout {
    static let pinnedSectionID = "pinned"
    static let needsYouSectionID = "needs-you"
    static let workingSectionID = "working"
    static let finishedSectionID = "finished"
    static let idleStoppedSectionID = "idle-stopped"
    /// Sections that start collapsed until opened (see `LeoSidebarPreferences`).
    static let defaultCollapsedSectionIDs: Set<String> = [idleStoppedSectionID]

    /// Last Activity: active rows first, newest streak first (B-063: busy
    /// agents hold their places rather than leapfrogging on each snapshot's
    /// one-second times); then the rest, newest snapshot time first; ties
    /// and rows without a time by name -- unless none of these rows has a
    /// time (no snapshot yet, or the daemon reports none), when the daemon's
    /// order is kept rather than a time invented (D-073, D-082).
    static func sorted(_ rows: [LeoAgentRow], by order: LeoSidebarSortOrder) -> [LeoAgentRow] {
        switch order {
        case .name:
            return rows.sorted(by: nameAscending)
        case .lastActivity:
            guard rows.contains(where: { activityTime($0) != nil }) else { return rows }
            return rows.sorted { lhs, rhs in
                activeFirst(lhs, rhs) ?? newerFirst(rankTime(lhs), rankTime(rhs)) ?? nameAscending(lhs, rhs)
            }
        }
    }

    /// The sort key: `last_activity_at` from the identity-checked `/state`
    /// snapshot attached to this row (D-074, D-075). Never a live
    /// `agent_activity` event, so events alone don't reorder rows.
    static func activityTime(_ row: LeoAgentRow) -> Date? { row.metadata?.lastActiveAt }

    /// Within a tier: an active row's streak start, else its activity time.
    private static func rankTime(_ row: LeoAgentRow) -> Date? { row.metadata?.activeSince ?? activityTime(row) }

    /// Nil when both rows are in the same tier.
    private static func activeFirst(_ lhs: LeoAgentRow, _ rhs: LeoAgentRow) -> Bool? {
        let lhsActive = lhs.metadata?.activeSince != nil
        let rhsActive = rhs.metadata?.activeSince != nil
        return lhsActive == rhsActive ? nil : lhsActive
    }

    /// Whether a section id is one of the daemon's user sections.
    static func isUserSectionID(_ id: String) -> Bool { id.hasPrefix(userSectionPrefix) }

    static func userSectionID(_ uuid: String) -> String { userSectionPrefix + uuid }

    /// The daemon's id inside a `section:<uuid>` section id.
    static func userSectionUUID(_ id: String) -> String? {
        isUserSectionID(id) ? String(id.dropFirst(userSectionPrefix.count)) : nil
    }

    private static let userSectionPrefix = "section:"

    /// `layout` is the host's daemon layout; nil (an old daemon, or none yet)
    /// keeps today's local Pinned. With one, Needs You still comes first, then
    /// the user's sections in stored order (each with its members in stored
    /// order, shown even when empty so it can take a drop), then the
    /// automatic groups for agents in no section.
    static func sections(
        rows: [LeoAgentRow], query: String, preferences: LeoSidebarPreferences, host: LeoHostID, layout: LeoSectionLayout? = nil
    ) -> [LeoSidebarSection] {
        if isFiltering(query) { return LeoSidebarSectioning.sections(for: filtered(rows, query: query, order: preferences.sortOrder)) }
        guard let layout else { return legacySections(rows: rows, preferences: preferences, host: host) }
        let needsYou = rows.filter(isNeedsYou)
        let grouping = LeoSectionGrouping.groups(agentNames: rows.map(\.name), layout: layout, excluded: Set(needsYou.map(\.name)))
        let byName = Dictionary(rows.map { ($0.name, $0) }) { first, _ in first }
        let users = grouping.sections.map { group in
            let id = userSectionID(group.section.id)
            return LeoSidebarSection(
                id: id, title: group.section.name, rows: group.members.compactMap { byName[$0] },
                isCollapsed: preferences.isCollapsed(id, host: host), user: group.section
            )
        }
        let ungrouped = Set(grouping.ungrouped)
        let automatic = Dictionary(grouping: rows.filter { ungrouped.contains($0.name) }) { autoSectionID(of: $0, preferences: preferences) }
            .sorted { lhs, rhs in
                let lhsRank = sectionRank(lhs.key)
                let rhsRank = sectionRank(rhs.key)
                return lhsRank != rhsRank ? lhsRank < rhsRank : lhs.key < rhs.key
            }
            .map { key, rows in section(id: key, rows: sorted(rows, by: preferences.sortOrder), preferences: preferences, host: host) }
        let needs = needsYou.isEmpty ? [] : [section(id: needsYouSectionID, rows: sorted(needsYou, by: preferences.sortOrder), preferences: preferences, host: host)]
        return needs + users + automatic
    }

    private static func legacySections(rows: [LeoAgentRow], preferences: LeoSidebarPreferences, host: LeoHostID) -> [LeoSidebarSection] {
        Dictionary(grouping: rows) { sectionID(of: $0, preferences: preferences) }
            .sorted { lhs, rhs in
                let lhsRank = sectionRank(lhs.key)
                let rhsRank = sectionRank(rhs.key)
                return lhsRank != rhsRank ? lhsRank < rhsRank : lhs.key < rhs.key
            }
            .map { key, rows in
                section(id: key, rows: sorted(rows, by: preferences.sortOrder), preferences: preferences, host: host)
            }
    }

    private static func section(id: String, rows: [LeoAgentRow], preferences: LeoSidebarPreferences, host: LeoHostID) -> LeoSidebarSection {
        let isNeedsYou = id == needsYouSectionID
        return LeoSidebarSection(
            id: id, title: title(forSection: id), rows: rows,
            isCollapsed: !isNeedsYou && preferences.isCollapsed(id, host: host),
            isCollapsible: !isNeedsYou,
            showsCount: isNeedsYou || preferences.groupBy == .attention,
            isAlert: isNeedsYou
        )
    }

    /// Rows a person can see, top to bottom: with a filter, the ranked
    /// matches (B-009); without, every row outside a collapsed section.
    static func visibleRows(
        rows: [LeoAgentRow], query: String, preferences: LeoSidebarPreferences, host: LeoHostID, layout: LeoSectionLayout? = nil
    ) -> [LeoAgentRow] {
        if isFiltering(query) { return filtered(rows, query: query, order: preferences.sortOrder) }
        return sections(rows: rows, query: "", preferences: preferences, host: host, layout: layout)
            .filter { !$0.isCollapsed }
            .flatMap(\.rows)
    }

    /// The unfiltered display order, collapsed sections included (Jump).
    static func orderedRows(_ rows: [LeoAgentRow], preferences: LeoSidebarPreferences, layout: LeoSectionLayout? = nil) -> [LeoAgentRow] {
        sections(rows: rows, query: "", preferences: preferences, host: .local, layout: layout).flatMap(\.rows)
    }

    /// The section a row is shown in when nothing is filtered: Needs You
    /// first, then Pinned, then the mode's own grouping.
    static func sectionID(of row: LeoAgentRow, preferences: LeoSidebarPreferences, layout: LeoSectionLayout? = nil) -> String {
        if isNeedsYou(row) { return needsYouSectionID }
        if let layout {
            return layout.section(containing: row.name).map { userSectionID($0.id) } ?? autoSectionID(of: row, preferences: preferences)
        }
        if preferences.pinned.contains(row.id) { return pinnedSectionID }
        return autoSectionID(of: row, preferences: preferences)
    }

    private static func isNeedsYou(_ row: LeoAgentRow) -> Bool { row.attention == .needsInput || row.attention == .errored }

    /// The mode's own grouping, for an agent in no user section.
    private static func autoSectionID(of row: LeoAgentRow, preferences: LeoSidebarPreferences) -> String {
        switch preferences.groupBy {
        case .status: return LeoSidebarSectioning.sectionKey(for: row.status)
        case .attention: return attentionSectionID(of: row)
        }
    }

    /// Finished by attention; working and compacting rows by their resolved
    /// state (a stopped agent's stale activity is not work); the rest are
    /// idle or stopped.
    private static func attentionSectionID(of row: LeoAgentRow) -> String {
        if row.attention == .finished { return finishedSectionID }
        switch LeoAgentRowState(row: row, error: nil).state {
        case .working, .compacting: return workingSectionID
        default: return idleStoppedSectionID
        }
    }

    static func title(forSection id: String) -> String {
        switch id {
        case needsYouSectionID: "Needs You"
        case pinnedSectionID: "Pinned"
        case workingSectionID: "Working"
        case finishedSectionID: "Finished"
        case idleStoppedSectionID: "Idle & Stopped"
        default: LeoSidebarSectioning.title(for: id)
        }
    }

    static func isFiltering(_ query: String) -> Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func filtered(_ rows: [LeoAgentRow], query: String, order: LeoSidebarSortOrder) -> [LeoAgentRow] {
        LeoSidebarReducers.filter(statusGroups(rows, order: order).flatMap(\.rows), query: query)
    }

    /// Status groups in rank order (unrecognised statuses last, by key),
    /// each sorted.
    private static func statusGroups(_ rows: [LeoAgentRow], order: LeoSidebarSortOrder) -> [(key: String, rows: [LeoAgentRow])] {
        Dictionary(grouping: rows) { LeoSidebarSectioning.sectionKey(for: $0.status) }
            .map { (key: $0.key, rows: sorted($0.value, by: order)) }
            .sorted { lhs, rhs in
                let lhsRank = statusRank(lhs.key)
                let rhsRank = statusRank(rhs.key)
                return lhsRank != rhsRank ? lhsRank < rhsRank : lhs.key < rhs.key
            }
    }

    /// Needs You, Pinned, the attention sections, then the status sections
    /// (unrecognised statuses last, by key).
    private static func sectionRank(_ id: String) -> Int {
        switch id {
        case needsYouSectionID: 0
        case pinnedSectionID: 1
        case workingSectionID: 2
        case finishedSectionID: 3
        case idleStoppedSectionID: 4
        default: 5 + statusRank(id)
        }
    }

    private static func statusRank(_ key: String) -> Int {
        switch key {
        case "running": 0
        case "starting": 1
        case "stopped": 2
        default: 3
        }
    }

    /// Nil when the times don't decide it: equal, or both unknown.
    private static func newerFirst(_ lhs: Date?, _ rhs: Date?) -> Bool? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): lhs == rhs ? nil : lhs > rhs
        case (.some, nil): true
        case (nil, .some): false
        case (nil, nil): nil
        }
    }

    private static func nameAscending(_ lhs: LeoAgentRow, _ rhs: LeoAgentRow) -> Bool {
        let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if comparison != .orderedSame { return comparison == .orderedAscending }
        if lhs.host != rhs.host { return String(describing: lhs.host) < String(describing: rhs.host) }
        return lhs.name < rhs.name
    }
}
