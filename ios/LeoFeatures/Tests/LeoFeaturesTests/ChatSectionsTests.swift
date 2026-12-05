import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// How the Chats tab splits its rows into the daemon's sidebar sections.
struct ChatSectionsTests {
    private static func agent(_ name: String, working: Bool = false, stopped: Bool = false) -> Agent {
        Agent(name: name, status: stopped ? .stopped : .running, activity: working ? .working : nil)
    }

    private static func row(
        _ name: String, daemon: PairedDaemon = .dionysus, second: Int? = nil, working: Bool = false, stopped: Bool = false, inFleet: Bool = true
    ) -> ChatRow {
        let agent = agent(name, working: working, stopped: stopped)
        return ChatRow(
            ref: AgentRef(daemonID: daemon.id, name: name), daemonName: nil, lastMessage: second.map { .make("m-\(name)", agent: name, second: $0) },
            unread: 0, isRunning: !stopped, section: .recent, agent: inFleet ? agent : nil
        )
    }

    @Test func assistantIsPinnedOnlyWhenFlat() {
        let assistant = Self.row("assistant", second: 1)
        let zeus = Self.row("zeus", second: 9)
        #expect(ChatList.isOrderedBefore(assistant, zeus, pinsAssistant: true))
        #expect(!ChatList.isOrderedBefore(assistant, zeus, pinsAssistant: false))
        #expect(ChatList.isOrderedBefore(zeus, assistant, pinsAssistant: false))
    }

    // MARK: build

    private static func section(_ id: String, _ name: String, _ agents: [String] = [], sort: LeoSectionSort = .manual) -> LeoAgentSection {
        LeoAgentSection(id: id, name: name, density: .rows, sort: sort, agents: agents)
    }

    private static func daemon(
        _ daemon: PairedDaemon = .dionysus, agents: [String], sections: [LeoAgentSection]? = nil
    ) -> AgentSection {
        AgentSection(
            daemon: daemon, connection: .connected, agents: agents.map { agent($0) },
            layout: sections.map { LeoSectionLayout(rev: 1, sections: $0) }
        )
    }

    private static func build(
        _ rows: [ChatRow], _ daemons: [AgentSection], filter: ChatFilter? = nil, search: String = ""
    ) -> [ChatSection] {
        ChatSections.build(rows, daemons: daemons, filter: filter, search: search)
    }

    private static func names(_ section: ChatSection) -> [String] { section.rows.map(\.ref.name) }

    @Test func groupsRowsBySectionInLayoutOrder() {
        let rows = [Self.row("a"), Self.row("b"), Self.row("c")]
        let layout = [Self.section("B", "Second", ["c"]), Self.section("A", "First", ["a", "b"])]
        let result = Self.build(rows, [Self.daemon(agents: ["a", "b", "c"], sections: layout)])
        let dionysus = PairedDaemon.dionysus.id
        #expect(result.map(\.id) == [.section(daemonID: dionysus, sectionID: "B"), .section(daemonID: dionysus, sectionID: "A")])
        #expect(result.map(\.heading?.title) == [.section("Second"), .section("First")])
        #expect(result.flatMap(Self.names).sorted() == ["a", "b", "c"])
    }

    @Test func ungroupedRowsGoUnderOther() {
        let rows = [Self.row("a"), Self.row("z"), Self.row("y")]
        let result = Self.build(rows, [Self.daemon(agents: ["a", "z", "y"], sections: [Self.section("A", "First", ["a"])])])
        #expect(result.map(\.id) == [.section(daemonID: PairedDaemon.dionysus.id, sectionID: "A"), .other(daemonID: PairedDaemon.dionysus.id)])
        #expect(result.last?.heading?.title == .other)
        #expect(Self.names(result[1]) == ["z", "y"])
    }

    @Test func emptySectionsAreDropped() {
        let rows = [Self.row("a"), Self.row("z")]
        let layout = [Self.section("E", "Empty"), Self.section("A", "First", ["a"]), Self.section("G", "Gone", ["deleted"])]
        let result = Self.build(rows, [Self.daemon(agents: ["a", "z"], sections: layout)])
        #expect(result.map(\.heading?.title) == [.section("First"), .other])

        // With no section left to show, the daemon has no headings at all.
        let bare = Self.build([Self.row("z")], [Self.daemon(agents: ["z"], sections: [Self.section("E", "Empty")])])
        #expect(bare.map(\.heading) == [nil])
        #expect(bare.flatMap(Self.names) == ["z"])
    }

    @Test func noLayoutIsOneFlatListWithoutHeadings() {
        let rows = [Self.row("b"), Self.row("a"), Self.row("assistant")]
        let result = Self.build(rows, [Self.daemon(agents: ["a", "b", "assistant"])])
        #expect(result == [ChatSection(id: .flat, heading: nil, rows: rows)])
    }

    @Test func workingGroupsButNeedsYouDoneAndSearchAreFlat() {
        let rows = [Self.row("a", working: true), Self.row("z", working: true)]
        let daemons = [Self.daemon(agents: ["a", "z"], sections: [Self.section("A", "First", ["a"])])]
        let flat = [ChatSection(id: .flat, heading: nil, rows: rows)]

        #expect(Self.build(rows, daemons, filter: .all).count == 2)
        #expect(Self.build(rows, daemons, filter: nil).count == 2)
        #expect(Self.build(rows, daemons, filter: .working).count == 2)
        #expect(Self.build(rows, daemons, filter: .needsYou) == flat)
        #expect(Self.build(rows, daemons, filter: .done) == flat)
        #expect(Self.build(rows, daemons, filter: .all, search: "  a ") == flat)
        #expect(Self.build(rows, daemons, filter: .working, search: "a") == flat)
        // Blank search is no search.
        #expect(Self.build(rows, daemons, filter: .all, search: "  ").count == 2)
    }
}
