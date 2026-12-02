import Foundation
import LeoKit

/// One block of the Agents list: a user section of a daemon, or the agents in
/// none. The diffable data source's section.
public struct AgentsListSection: Equatable, Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        public let daemonID: String
        /// `section:<uuid>` for a user section, `ungrouped` for the rest.
        public let key: String

        public init(daemonID: String, key: String) {
            self.daemonID = daemonID
            self.key = key
        }
    }

    public enum Heading: Equatable, Sendable {
        /// A user section's name.
        case section(String)
        /// Titles the agents in no section when sections sit above them.
        case other
    }

    /// What the block's header shows.
    public struct Header: Equatable, Sendable {
        public let daemon: PairedDaemon
        public let connection: ConnectionStatus
        /// The daemon's name and status: on its first block, when several daemons are paired.
        public let showsDaemon: Bool
        public let heading: Heading?

        public var hasContent: Bool { showsDaemon || heading != nil }
    }

    public let id: ID
    public let header: Header
    public let density: LeoSectionDensity
    public let agents: [Agent]

    public var heading: Heading? { header.heading }
}

/// Splits each daemon's agents into the blocks the Agents list shows. Pure, so
/// the mapping is testable without a view.
public enum AgentsSnapshotBuilder {
    static let ungroupedKey = "ungrouped"

    /// Per daemon, in the given order: its non-empty user sections in stored
    /// order, then the agents in none. iOS has no Needs You group, so nothing
    /// is excluded from a section. A daemon with no agents keeps one empty block
    /// so its header shows.
    public static func build(_ daemons: [AgentSection]) -> [AgentsListSection] {
        let showsDaemonHeaders = daemons.count > 1
        return daemons.flatMap { daemon in
            let blocks = blocks(of: daemon)
            return blocks.enumerated().map { index, block in
                AgentsListSection(
                    id: .init(daemonID: daemon.id, key: block.key),
                    header: .init(
                        daemon: daemon.daemon, connection: daemon.connection,
                        showsDaemon: showsDaemonHeaders && index == 0, heading: block.heading
                    ),
                    density: block.density, agents: block.agents
                )
            }
        }
    }

    private struct Block {
        let key: String
        let heading: AgentsListSection.Heading?
        let density: LeoSectionDensity
        let agents: [Agent]
    }

    private static func blocks(of daemon: AgentSection) -> [Block] {
        guard let layout = daemon.layout else { return [ungrouped(daemon.agents, heading: nil)] }
        let byName = Dictionary(daemon.agents.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let grouping = LeoSectionGrouping.groups(agentNames: daemon.agents.map(\.name), layout: layout, excluded: [])
        let sections = grouping.sections.filter { !$0.members.isEmpty }.map { group in
            Block(
                key: "section:\(group.section.id)", heading: .section(group.section.name),
                density: group.section.density, agents: group.members.compactMap { byName[$0] }
            )
        }
        let rest = grouping.ungrouped.compactMap { byName[$0] }
        if sections.isEmpty { return [ungrouped(rest, heading: nil)] }
        return rest.isEmpty ? sections : sections + [ungrouped(rest, heading: .other)]
    }

    private static func ungrouped(_ agents: [Agent], heading: AgentsListSection.Heading?) -> Block {
        Block(key: ungroupedKey, heading: heading, density: .rows, agents: agents)
    }
}
