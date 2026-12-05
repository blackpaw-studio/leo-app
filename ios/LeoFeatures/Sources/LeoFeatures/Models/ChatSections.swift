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
        daemons.flatMap { daemon -> [ChatSection] in
            guard let layout = daemon.layout else { return [] }
            let mine = visible.filter { $0.ref.daemonID == daemon.id }
            let grouping = LeoSectionGrouping.groups(agentNames: daemon.agents.map(\.name), layout: layout, excluded: [])
            let sectioned = Set(grouping.sections.flatMap(\.members))
            let blocks = grouping.sections.map { group in
                let members = Set(group.members)
                return ChatSection(
                    id: .section(daemonID: daemon.id, sectionID: group.section.id),
                    heading: ChatSection.Heading(daemonName: nil, title: .section(group.section.name)),
                    rows: mine.filter { members.contains($0.ref.name) }
                )
            }
            let shown = blocks.filter { !$0.rows.isEmpty }
            let rest = mine.filter { !sectioned.contains($0.ref.name) }
            guard !shown.isEmpty else { return [ChatSection(id: .other(daemonID: daemon.id), heading: nil, rows: mine)] }
            guard !rest.isEmpty else { return shown }
            return shown + [ChatSection(id: .other(daemonID: daemon.id), heading: ChatSection.Heading(daemonName: nil, title: .other), rows: rest)]
        }
    }
}
