import Foundation
import LeoKit

/// One block of the Chats list: a run of rows under an optional heading.
public struct ChatSection: Equatable, Identifiable, Sendable {
    /// Stable per daemon and section, so a row moving between sections is a move.
    public enum ID: Hashable, Sendable {
        /// The whole list, when no daemon shows headings.
        case flat
        case section(daemonID: String, sectionID: String)
        /// A daemon's rows in no section, or all of them when it has no headed sections.
        case other(daemonID: String)
    }

    public struct Heading: Equatable, Sendable {
        public enum Title: Equatable, Sendable {
            case section(String)
            case other
        }

        /// Set only when more than one daemon is paired.
        public let daemonName: String?
        public let title: Title
    }

    public let id: ID
    public let heading: Heading?
    public let rows: [ChatRow]
}

/// Splits the Chats rows by each daemon's sidebar sections, the layout the Agents tab shows.
public enum ChatSections {
    public static func build(_ visible: [ChatRow], daemons: [AgentSection], filter: ChatFilter?, search: String) -> [ChatSection] {
        guard groups(filter: filter, search: search) else { return flat(visible) }
        let showsDaemon = daemons.count > 1
        let perDaemon = daemons.map { daemon in blocks(of: daemon, showsDaemon: showsDaemon, rows: visible.filter { $0.ref.daemonID == daemon.id }) }
        guard perDaemon.contains(where: \.isHeaded) else { return flat(visible) }
        // A row of a daemon the fleet no longer lists is still shown, after the rest.
        let known = Set(daemons.map(\.id))
        let orphans = visible.filter { !known.contains($0.ref.daemonID) }
        return perDaemon.flatMap(\.sections) + (orphans.isEmpty ? [] : [ChatSection(id: .flat, heading: nil, rows: orphans)])
    }

    /// Needs you, Done and search results answer "what is this?", not "where does it live?".
    private static func groups(filter: ChatFilter?, search: String) -> Bool {
        let isSearching = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return !isSearching && [.all, .working].contains(filter ?? .all)
    }

    private static func sorted(_ rows: [ChatRow]) -> [ChatRow] {
        rows.sorted { ChatList.isOrderedBefore($0, $1, pinsAssistant: false) }
    }

    private static func flat(_ rows: [ChatRow]) -> [ChatSection] { [ChatSection(id: .flat, heading: nil, rows: rows)] }

    private struct DaemonBlocks {
        let isHeaded: Bool
        let sections: [ChatSection]
    }

    private static func blocks(of daemon: AgentSection, showsDaemon: Bool, rows: [ChatRow]) -> DaemonBlocks {
        // An idle daemon (no visible rows) adds nothing, not a blank header strip.
        let headless = DaemonBlocks(
            isHeaded: false, sections: rows.isEmpty ? [] : [ChatSection(id: .other(daemonID: daemon.id), heading: nil, rows: rows)]
        )
        guard let layout = daemon.layout else { return headless }
        let grouping = LeoSectionGrouping.groups(agentNames: daemon.agents.map(\.name), layout: layout, excluded: [])
        let daemonName = showsDaemon ? daemon.daemon.name : nil
        let sectioned = Set(grouping.sections.flatMap(\.members))
        let shown = grouping.sections.compactMap { group -> ChatSection? in
            let members = Set(group.members)
            let inSection = sorted(rows.filter { members.contains($0.ref.name) })
            guard !inSection.isEmpty else { return nil }
            return ChatSection(
                id: .section(daemonID: daemon.id, sectionID: group.section.id),
                heading: ChatSection.Heading(daemonName: daemonName, title: .section(group.section.name)), rows: inSection
            )
        }
        guard !shown.isEmpty else { return headless }
        let rest = sorted(rows.filter { !sectioned.contains($0.ref.name) })
        let other = ChatSection(id: .other(daemonID: daemon.id), heading: ChatSection.Heading(daemonName: daemonName, title: .other), rows: rest)
        return DaemonBlocks(isHeaded: true, sections: rest.isEmpty ? shown : shown + [other])
    }
}
