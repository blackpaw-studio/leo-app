import Foundation
import LeoKit

/// One block of the Agents list: a user section of a daemon, or the agents in
/// none. The diffable data source's section.
public struct AgentsListSection: Equatable, Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        public let daemonID: String
        /// `section:<uuid>` for a user section, `ungrouped` for the rest.
        public let key: String
        /// True for the second collection section a Focus block uses: its
        /// helpers, which scroll sideways under the full-width card.
        public let isHelpers: Bool

        public init(daemonID: String, key: String, isHelpers: Bool = false) {
            self.daemonID = daemonID
            self.key = key
            self.isHelpers = isHelpers
        }

        /// The helpers section that follows this block's own.
        public var helpers: ID { ID(daemonID: daemonID, key: key, isHelpers: true) }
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

        public init(daemon: PairedDaemon, connection: ConnectionStatus, showsDaemon: Bool, heading: Heading?) {
            self.daemon = daemon
            self.connection = connection
            self.showsDaemon = showsDaemon
            self.heading = heading
        }

        public var hasContent: Bool { showsDaemon || heading != nil }
    }

    public let id: ID
    public let header: Header
    public let style: LeoSectionStyle
    /// Every member, in the section's displayed order (the Focus agent is among them; `focus` names it).
    public let agents: [Agent]
    /// A Focus section's card agent: the first manual member, whatever the sort.
    public let focus: Agent?
    /// A Focus section's other members, in displayed order.
    public let helpers: [Agent]

    public init(id: ID, header: Header, style: LeoSectionStyle, agents: [Agent], focus: Agent? = nil, helpers: [Agent] = []) {
        self.id = id
        self.header = header
        self.style = style
        self.agents = agents
        self.focus = focus
        self.helpers = helpers
    }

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
                    style: block.style, agents: block.agents, focus: block.focus, helpers: block.helpers
                )
            }
        }
    }

    private struct Block {
        let key: String
        let heading: AgentsListSection.Heading?
        let style: LeoSectionStyle
        let agents: [Agent]
        var focus: Agent?
        var helpers: [Agent] = []
    }

    private static func blocks(of daemon: AgentSection) -> [Block] {
        guard let layout = daemon.layout else { return [ungrouped(daemon.agents, heading: nil)] }
        let byName = Dictionary(daemon.agents.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let grouping = LeoSectionGrouping.groups(agentNames: daemon.agents.map(\.name), layout: layout, excluded: [])
        let sections = grouping.sections.filter { !$0.members.isEmpty }.map { group in
            block(of: group.section, members: group.members.compactMap { byName[$0] })
        }
        let rest = grouping.ungrouped.compactMap { byName[$0] }
        if sections.isEmpty { return [ungrouped(rest, heading: nil)] }
        return rest.isEmpty ? sections : sections + [ungrouped(rest, heading: .other)]
    }

    private static func block(of section: LeoAgentSection, members: [Agent]) -> Block {
        let shown = LeoAgentOrdering.ordered(members, key: \.sortKey, by: section.sort)
        var block = Block(key: "section:\(section.id)", heading: .section(section.name), style: section.style, agents: shown)
        guard section.style == .focus else { return block }
        // The card follows the stored order, so a sort never hops it between agents.
        let split = LeoSectionFocus.split(stored: section.agents, shown: shown.map(\.name))
        block.focus = shown.first { $0.name == split.focus }
        block.helpers = shown.filter { $0.name != split.focus }
        return block
    }

    private static func ungrouped(_ agents: [Agent], heading: AgentsListSection.Heading?) -> Block {
        Block(key: ungroupedKey, heading: heading, style: .rows, agents: agents)
    }
}

extension Agent {
    /// What the shared section ordering reads. iOS tracks no `activeSince`, so
    /// Activity sort is newest-first without the Mac's busy-streak tier.
    fileprivate var sortKey: LeoAgentSortKey {
        LeoAgentSortKey(
            name: name, displayName: displayName, lastActivity: lastActivityAt.flatMap(Self.date),
            activeSince: nil, status: sortStatus, spawnedAt: spawnedAt.flatMap(Self.date)
        )
    }

    private var sortStatus: LeoAgentSortStatus {
        switch priority {
        case .needsInput, .errored: .needsYou
        case .working: .working
        case .stopped: .stopped
        default: .runningOrIdle
        }
    }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601)) ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
    }
}
