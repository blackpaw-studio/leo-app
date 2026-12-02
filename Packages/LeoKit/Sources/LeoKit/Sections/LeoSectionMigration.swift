import Foundation

/// The Mac's one-time move from local Pinned to a daemon section, and the
/// "group your assistants" suggestion. Both are pure decisions; the caller
/// owns the per-host "ran once" and "dismissed" flags.
public enum LeoSectionMigration {
    public static let pinnedSectionName = "Pinned"
    public static let assistantsSectionName = "Assistants"
    public static let defaultSuggestionMinimum = 3

    public enum Plan: Equatable, Sendable {
        case nothing
        /// PUT this layout (its `rev` is the `base_rev` to send), then clear the local pins.
        case put(LeoSectionLayout)
        /// The daemon already has a layout: drop the local pins, merge nothing.
        case clearLocalOnly
    }

    /// A 409 (another client wrote first) or a 400 (the daemon refused the
    /// layout) on the `.put` this returns means the migration cannot proceed:
    /// handle it as `.clearLocalOnly`, so the local pins are dropped and the
    /// daemon's layout wins.
    public static func plan(
        server: LeoSectionLayout, localPins: [String], makeID: () -> String = { UUID().uuidString }
    ) -> Plan {
        let pins = localPins.filter { !$0.isEmpty }.uniqued()
        guard !pins.isEmpty else { return .nothing }
        guard server.rev == 0 else { return .clearLocalOnly }
        let pinned = LeoAgentSection(id: makeID(), name: pinnedSectionName, density: .rows, agents: pins)
        return .put(LeoSectionLayout(rev: server.rev, sections: server.sections + [pinned]))
    }

    /// The repo-less agents that are in no section, in input order, or nil
    /// when there are fewer than `minimum`.
    public static func assistantSuggestion(
        agents: [LeoAgent], layout: LeoSectionLayout, minimum: Int = defaultSuggestionMinimum
    ) -> [String]? {
        let names = agents.filter { $0.repo == nil && layout.section(containing: $0.name) == nil }.map(\.name)
        return names.count >= minimum ? names : nil
    }
}
