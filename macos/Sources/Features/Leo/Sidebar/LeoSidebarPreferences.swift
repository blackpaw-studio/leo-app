import Foundation
import LeoKit

/// Agents ▸ Sort By (B-010).
enum LeoSidebarSortOrder: String, Codable, CaseIterable, Sendable {
    /// Newest daemon-reported activity first; unknown times after, by name.
    case lastActivity
    case name
}

/// Agents ▸ Group By: the default status sections, or the opt-in
/// attention sections (Needs You / Working / Finished / Idle & Stopped).
enum LeoSidebarGroupBy: String, Codable, CaseIterable, Sendable {
    case status
    case attention
}

/// The sidebar's remembered arrangement: sort order, grouping, pinned
/// agents (keyed by host + name, kept even while the agent is absent),
/// each host's collapsed sections and the machines folded to their header. A section that starts collapsed
/// (`LeoSidebarLayout.defaultCollapsedSectionIDs`) is remembered open in
/// `expanded` instead. Agents' dispatch rows (B-331) follow `hidesSubagents`
/// (View ▸ Hide Subagents), except for the agents in `toggledSubagents`,
/// which the user flipped from it with their own chevron.
struct LeoSidebarPreferences: Codable, Equatable, Sendable {
    var sortOrder: LeoSidebarSortOrder
    var groupBy: LeoSidebarGroupBy
    var pinned: Set<LeoAgentRow.ID>
    var collapsed: [LeoHostID: Set<String>]
    var expanded: [LeoHostID: Set<String>]
    var collapsedMachines: Set<LeoHostID>
    var hidesSubagents: Bool
    var toggledSubagents: Set<LeoAgentRow.ID>
    /// Plugin sidebar sections the user opened (`pluginSectionKey`); they all start collapsed.
    var expandedPluginSections: Set<String>
    /// B-438: the top-level sections in the order the user put them
    /// (`LeoSidebarSectionOrder` keys). Empty until the first move; a
    /// section that isn't in it goes at the bottom.
    var sectionOrder: [String]
    /// Hosts whose local pins already moved into a daemon section (or were
    /// dropped for one): the migration runs once per host.
    var sectionsMigratedHosts: Set<LeoHostID>
    /// Hosts where the user declined "Group N assistants as tiles?".
    var dismissedAssistantSuggestionHosts: Set<LeoHostID>

    init(
        sortOrder: LeoSidebarSortOrder = .lastActivity, groupBy: LeoSidebarGroupBy = .status,
        pinned: Set<LeoAgentRow.ID> = [], collapsed: [LeoHostID: Set<String>] = [:],
        expanded: [LeoHostID: Set<String>] = [:], collapsedMachines: Set<LeoHostID> = [],
        hidesSubagents: Bool = false, toggledSubagents: Set<LeoAgentRow.ID> = [],
        expandedPluginSections: Set<String> = [], sectionOrder: [String] = [],
        sectionsMigratedHosts: Set<LeoHostID> = [], dismissedAssistantSuggestionHosts: Set<LeoHostID> = []
    ) {
        self.sortOrder = sortOrder
        self.groupBy = groupBy
        self.pinned = pinned
        self.collapsed = collapsed
        self.expanded = expanded
        self.collapsedMachines = collapsedMachines
        self.hidesSubagents = hidesSubagents
        self.toggledSubagents = toggledSubagents
        self.expandedPluginSections = expandedPluginSections
        self.sectionOrder = sectionOrder
        self.sectionsMigratedHosts = sectionsMigratedHosts
        self.dismissedAssistantSuggestionHosts = dismissedAssistantSuggestionHosts
    }

    /// Lenient: a field that's missing or unreadable falls back to its
    /// default instead of discarding the others.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = LeoSidebarPreferences()
        sortOrder = (try? container.decodeIfPresent(LeoSidebarSortOrder.self, forKey: .sortOrder)) ?? defaults.sortOrder
        groupBy = (try? container.decodeIfPresent(LeoSidebarGroupBy.self, forKey: .groupBy)) ?? defaults.groupBy
        pinned = (try? container.decodeIfPresent(Set<LeoAgentRow.ID>.self, forKey: .pinned)) ?? defaults.pinned
        collapsed = (try? container.decodeIfPresent([LeoHostID: Set<String>].self, forKey: .collapsed)) ?? defaults.collapsed
        expanded = (try? container.decodeIfPresent([LeoHostID: Set<String>].self, forKey: .expanded)) ?? defaults.expanded
        collapsedMachines = (try? container.decodeIfPresent(Set<LeoHostID>.self, forKey: .collapsedMachines)) ?? defaults.collapsedMachines
        hidesSubagents = (try? container.decodeIfPresent(Bool.self, forKey: .hidesSubagents)) ?? defaults.hidesSubagents
        toggledSubagents = (try? container.decodeIfPresent(Set<LeoAgentRow.ID>.self, forKey: .toggledSubagents)) ?? defaults.toggledSubagents
        expandedPluginSections = (try? container.decodeIfPresent(Set<String>.self, forKey: .expandedPluginSections)) ?? defaults.expandedPluginSections
        sectionOrder = (try? container.decodeIfPresent([String].self, forKey: .sectionOrder)) ?? defaults.sectionOrder
        sectionsMigratedHosts = (try? container.decodeIfPresent(Set<LeoHostID>.self, forKey: .sectionsMigratedHosts)) ?? defaults.sectionsMigratedHosts
        dismissedAssistantSuggestionHosts = (try? container.decodeIfPresent(Set<LeoHostID>.self, forKey: .dismissedAssistantSuggestionHosts))
            ?? defaults.dismissedAssistantSuggestionHosts
    }

    static func decode(_ data: Data?) -> LeoSidebarPreferences {
        guard let data, let decoded = try? JSONDecoder().decode(LeoSidebarPreferences.self, from: data) else { return LeoSidebarPreferences() }
        return decoded
    }

    func encoded() -> Data? { try? JSONEncoder().encode(self) }

    func isCollapsed(_ sectionID: String, host: LeoHostID) -> Bool {
        if collapsed[host]?.contains(sectionID) == true { return true }
        guard LeoSidebarLayout.defaultCollapsedSectionIDs.contains(sectionID) else { return false }
        return expanded[host]?.contains(sectionID) != true
    }

    static func pluginSectionKey(plugin: String, section: String) -> String { "\(plugin)\u{1F}\(section)" }

    func isPluginSectionCollapsed(_ key: String) -> Bool { !expandedPluginSections.contains(key) }

    func setting(pluginSection key: String, collapsed isCollapsed: Bool) -> LeoSidebarPreferences {
        var updated = self
        if isCollapsed { updated.expandedPluginSections.remove(key) } else { updated.expandedPluginSections.insert(key) }
        return updated
    }

    /// Whether `id`'s dispatch rows are collapsed: the global setting,
    /// flipped for the agents the user toggled on their own.
    func isSubagentsCollapsed(_ id: LeoAgentRow.ID) -> Bool {
        hidesSubagents != toggledSubagents.contains(id)
    }

    func togglingSubagents(of id: LeoAgentRow.ID) -> LeoSidebarPreferences {
        var updated = self
        updated.toggledSubagents = toggledSubagents.symmetricDifference([id])
        return updated
    }

    /// Hides or shows every agent's dispatch rows at once, dropping the
    /// per-agent exceptions.
    func settingHidesSubagents(_ hides: Bool) -> LeoSidebarPreferences {
        var updated = self
        updated.hidesSubagents = hides
        updated.toggledSubagents = []
        return updated
    }

    func with(sortOrder: LeoSidebarSortOrder) -> LeoSidebarPreferences {
        var updated = self
        updated.sortOrder = sortOrder
        return updated
    }

    func with(groupBy: LeoSidebarGroupBy) -> LeoSidebarPreferences {
        var updated = self
        updated.groupBy = groupBy
        return updated
    }

    func with(sectionOrder: [String]) -> LeoSidebarPreferences {
        var updated = self
        updated.sectionOrder = sectionOrder
        return updated
    }

    func togglingPin(_ id: LeoAgentRow.ID) -> LeoSidebarPreferences {
        var updated = self
        updated.pinned = pinned.symmetricDifference([id])
        return updated
    }

    /// The names pinned on `host`, in a stable order.
    func pinnedNames(on host: LeoHostID) -> [String] {
        pinned.filter { $0.host == host }.map(\.name).sorted()
    }

    /// `host`'s pins moved into a daemon section (or dropped for one): they are
    /// cleared, other hosts' stay, and the host won't migrate again.
    func migratingSections(of host: LeoHostID) -> LeoSidebarPreferences {
        var updated = self
        updated.pinned = pinned.filter { $0.host != host }
        updated.sectionsMigratedHosts.insert(host)
        return updated
    }

    func dismissingAssistantSuggestion(on host: LeoHostID) -> LeoSidebarPreferences {
        var updated = self
        updated.dismissedAssistantSuggestionHosts.insert(host)
        return updated
    }

    func setting(_ sectionID: String, collapsed isCollapsed: Bool, host: LeoHostID) -> LeoSidebarPreferences {
        var updated = self
        if LeoSidebarLayout.defaultCollapsedSectionIDs.contains(sectionID) {
            updated.expanded = Self.updating(expanded, host: host, sectionID, contains: !isCollapsed)
        } else {
            updated.collapsed = Self.updating(collapsed, host: host, sectionID, contains: isCollapsed)
        }
        return updated
    }

    func setting(machine host: LeoHostID, collapsed isCollapsed: Bool) -> LeoSidebarPreferences {
        var updated = self
        if isCollapsed { updated.collapsedMachines.insert(host) } else { updated.collapsedMachines.remove(host) }
        return updated
    }

    private static func updating(
        _ hosts: [LeoHostID: Set<String>], host: LeoHostID, _ sectionID: String, contains: Bool
    ) -> [LeoHostID: Set<String>] {
        let current = hosts[host] ?? []
        let updated = contains ? current.union([sectionID]) : current.subtracting([sectionID])
        var result = hosts
        result[host] = updated.isEmpty ? nil : updated
        return result
    }
}

/// Where `LeoSidebarModel` keeps its preferences; injected so tests use an
/// isolated in-memory store.
protocol LeoSidebarPreferencesStore: AnyObject {
    func load() -> LeoSidebarPreferences
    func save(_ preferences: LeoSidebarPreferences)
}

final class LeoInMemorySidebarPreferencesStore: LeoSidebarPreferencesStore {
    private var stored: LeoSidebarPreferences

    init(_ preferences: LeoSidebarPreferences = LeoSidebarPreferences()) { stored = preferences }

    func load() -> LeoSidebarPreferences { stored }
    func save(_ preferences: LeoSidebarPreferences) { stored = preferences }
}

final class LeoUserDefaultsSidebarPreferencesStore: LeoSidebarPreferencesStore {
    static let key = "leo.sidebarPreferences"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) { self.defaults = defaults }

    func load() -> LeoSidebarPreferences { LeoSidebarPreferences.decode(defaults.data(forKey: Self.key)) }

    func save(_ preferences: LeoSidebarPreferences) {
        guard let data = preferences.encoded() else { return }
        defaults.set(data, forKey: Self.key)
    }
}
