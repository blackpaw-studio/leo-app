import Foundation

/// Splits a machine's agents into its user sections and the rest. Shared by
/// the Mac and iOS sidebars so both group identically.
public enum LeoSectionGrouping {
    public struct Group: Equatable, Sendable, Identifiable {
        public let section: LeoAgentSection
        /// Live agents in the section's stored order.
        public let members: [String]

        public var id: String { section.id }

        public init(section: LeoAgentSection, members: [String]) {
            self.section = section
            self.members = members
        }
    }

    public struct Result: Equatable, Sendable {
        /// Every stored section in stored order, even one with no live members.
        public let sections: [Group]
        /// Agents in no section, in input order.
        public let ungrouped: [String]
    }

    /// `excluded` holds the agents the caller places itself (Needs You): they
    /// appear in neither a section nor `ungrouped`, and return to their
    /// section when they leave the set. Names in the layout that are not in
    /// `agentNames` (deleted agents) are dropped.
    public static func groups(agentNames: [String], layout: LeoSectionLayout, excluded: Set<String>) -> Result {
        let live = Set(agentNames).subtracting(excluded)
        let sectioned = Set(layout.sections.flatMap(\.agents))
        return Result(
            sections: layout.sections.map { Group(section: $0, members: $0.agents.filter(live.contains)) },
            ungrouped: agentNames.filter { live.contains($0) && !sectioned.contains($0) }
        )
    }
}
