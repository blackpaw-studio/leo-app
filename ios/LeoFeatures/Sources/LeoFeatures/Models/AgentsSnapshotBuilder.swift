import Foundation
import LeoKit

/// One block of the Agents list: a user section of a daemon, or the agents in
/// none. The diffable data source's section.
public struct AgentsListSection: Equatable, Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        public let daemonID: String
        /// `section:<uuid>` for a user section, `ungrouped` for the rest.
        public let key: String
        public let part: Part

        /// Which of a block's collection sections this is. A Focus block adds
        /// its helpers (they scroll sideways under the full-width card); a
        /// block that hides stopped agents adds the row that reveals them.
        public enum Part: Hashable, Sendable {
            case main, helpers, stopped
        }

        public init(daemonID: String, key: String, part: Part = .main) {
            self.daemonID = daemonID
            self.key = key
            self.part = part
        }

        /// The block itself, whichever of its parts this is.
        public var main: ID { ID(daemonID: daemonID, key: key) }
        /// The helpers section that follows this block's own.
        public var helpers: ID { ID(daemonID: daemonID, key: key, part: .helpers) }
        /// The "N stopped" row's section, last in the block.
        public var stopped: ID { ID(daemonID: daemonID, key: key, part: .stopped) }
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
    /// The section hides its stopped agents: how many are out of `agents`
    /// (while revealed, how many a tap hides again). Zero when none stopped.
    public let stoppedCount: Int
    /// The user revealed this section's stopped agents.
    public let isStoppedRevealed: Bool

    public init(
        id: ID, header: Header, style: LeoSectionStyle, agents: [Agent], focus: Agent? = nil, helpers: [Agent] = [],
        stoppedCount: Int = 0, isStoppedRevealed: Bool = false
    ) {
        self.id = id
        self.header = header
        self.style = style
        self.agents = agents
        self.focus = focus
        self.helpers = helpers
        self.stoppedCount = stoppedCount
        self.isStoppedRevealed = isStoppedRevealed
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
    public static func build(
        _ daemons: [AgentSection], selected: AgentRef? = nil, revealed: Set<AgentsListSection.ID> = [],
        unread: Set<AgentRef> = []
    ) -> [AgentsListSection] {
        let showsDaemonHeaders = daemons.count > 1
        return daemons.flatMap { daemon in
            let blocks = blocks(of: daemon, selected: selected, revealed: revealed, unread: unread)
            return blocks.enumerated().map { index, block in
                AgentsListSection(
                    id: .init(daemonID: daemon.id, key: block.key),
                    header: .init(
                        daemon: daemon.daemon, connection: daemon.connection,
                        showsDaemon: showsDaemonHeaders && index == 0, heading: block.heading
                    ),
                    style: block.style, agents: block.agents, focus: block.focus, helpers: block.helpers,
                    stoppedCount: block.stoppedCount, isStoppedRevealed: block.isStoppedRevealed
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
        var stoppedCount = 0
        var isStoppedRevealed = false
    }

    private static func blocks(of daemon: AgentSection, selected: AgentRef?, revealed: Set<AgentsListSection.ID>, unread: Set<AgentRef>) -> [Block] {
        guard let layout = daemon.layout else { return [ungrouped(daemon.agents, heading: nil)] }
        let byName = Dictionary(daemon.agents.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let grouping = LeoSectionGrouping.groups(agentNames: daemon.agents.map(\.name), layout: layout, excluded: [])
        let sections = grouping.sections.filter { !$0.members.isEmpty }.map { group in
            let id = AgentsListSection.ID(daemonID: daemon.id, key: key(of: group.section))
            return block(
                of: group.section, members: group.members.compactMap { byName[$0] },
                kept: Set((unread.union(selected.map { [$0] } ?? [])).filter { $0.daemonID == daemon.id }.map(\.name)), isRevealed: revealed.contains(id)
            )
        }
        let rest = grouping.ungrouped.compactMap { byName[$0] }
        if sections.isEmpty { return [ungrouped(rest, heading: nil)] }
        return rest.isEmpty ? sections : sections + [ungrouped(rest, heading: .other)]
    }

    private static func key(of section: LeoAgentSection) -> String { "section:\(section.id)" }

    /// - `kept`: the selected and unread agents of this daemon, which stay shown even when stopped.
    /// - `isRevealed`: the user revealed this section's stopped agents.
    private static func block(of section: LeoAgentSection, members: [Agent], kept: Set<String>, isRevealed: Bool) -> Block {
        let visibility = section.hidesStopped ? stoppedVisibility(of: members, kept: kept, isRevealed: isRevealed) : nil
        let visible = visibility?.shown ?? members
        let shown = LeoAgentOrdering.ordered(visible, key: \.sortKey, by: section.sort)
        var block = Block(key: key(of: section), heading: .section(section.name), style: section.style, agents: shown)
        block.stoppedCount = visibility?.hiddenCount ?? 0
        block.isStoppedRevealed = isRevealed && block.stoppedCount > 0
        guard section.style == .focus else { return block }
        // The card follows the stored order, so a sort never hops it between agents.
        let split = LeoSectionFocus.split(stored: section.agents, shown: shown.map(\.name))
        block.focus = shown.first { $0.name == split.focus }
        block.helpers = shown.filter { $0.name != split.focus }
        return block
    }

    /// What a hiding section shows. The count is what the row names: the
    /// stopped agents that aren't the selected one, whether or not revealed.
    private static func stoppedVisibility(of members: [Agent], kept: Set<String>, isRevealed: Bool) -> (shown: [Agent], hiddenCount: Int) {
        let names = members.map(\.name)
        let stopped = Set(members.filter(\.hidesWhenStopped).map(\.name))
        let hiding = LeoSectionStoppedFilter.split(members: names, isStopped: stopped.contains, keep: kept)
        let shown = isRevealed ? names : hiding.shown
        let visible = Set(shown)
        return (members.filter { visible.contains($0.name) }, hiding.hiddenCount)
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

    /// Whether Hide Stopped hides it. An agent that finished or needs the
    /// user and then stopped stays shown, as the Mac keeps it in Done or Needs
    /// You. A moved agent's dormant record counts as stopped.
    fileprivate var hidesWhenStopped: Bool {
        guard isStopped || isMoved else { return false }
        switch attention?.state {
        case .needsInput, .errored, .finished: return false
        default: return true
        }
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
