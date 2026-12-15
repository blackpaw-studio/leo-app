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
        #expect(result.map(Self.names) == [["c"], ["a", "b"]])
    }

    @Test func hideStoppedDoesNotAffectChats() {
        let rows = [Self.row("a"), Self.row("b", stopped: true)]
        let hiding = LeoAgentSection(id: "A", name: "First", density: .rows, hideStopped: true, agents: ["a", "b"])
        let result = Self.build(rows, [Self.daemon(agents: ["a", "b"], sections: [hiding])])
        #expect(result.flatMap(Self.names) == ["a", "b"])
    }

    @Test func ungroupedRowsGoUnderOther() {
        let rows = [Self.row("a"), Self.row("z"), Self.row("y")]
        let result = Self.build(rows, [Self.daemon(agents: ["a", "z", "y"], sections: [Self.section("A", "First", ["a"])])])
        #expect(result.map(\.id) == [.section(daemonID: PairedDaemon.dionysus.id, sectionID: "A"), .other(daemonID: PairedDaemon.dionysus.id)])
        #expect(result.last?.heading?.title == .other)
        #expect(Self.names(result[1]) == ["y", "z"])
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

    @Test func rowsInASectionKeepChatOrder() {
        // Handed over in the wrong order, with a stored order and sort that disagree with chat order.
        let rows = [
            Self.row("old", second: 1), Self.row("busy", second: 0, working: true), Self.row("new", second: 9), Self.row("quiet-b"), Self.row("quiet-a")
        ]
        let section = Self.section("A", "First", ["quiet-b", "new", "old", "busy", "quiet-a"], sort: .name)
        let result = Self.build(rows, [Self.daemon(agents: ["old", "busy", "new", "quiet-a", "quiet-b"], sections: [section])])
        #expect(result.flatMap(Self.names) == ["busy", "new", "old", "quiet-a", "quiet-b"])
    }

    @Test func assistantIsNotPinnedWhenGrouped() {
        let rows = [Self.row("assistant", second: 1), Self.row("zeus", second: 9), Self.row("hera", second: 5)]
        let layout = [Self.section("A", "Assistants", ["assistant", "zeus"])]
        let result = Self.build(rows, [Self.daemon(agents: ["assistant", "zeus", "hera"], sections: layout)])
        #expect(Self.names(result[0]) == ["zeus", "assistant"])
        #expect(Self.names(result[1]) == ["hera"])
    }

    @Test func deletedAgentGoesToOtherStoppedStays() {
        let rows = [Self.row("live"), Self.row("stopped", stopped: true), Self.row("deleted", inFleet: false)]
        let layout = [Self.section("A", "First", ["live", "stopped", "deleted"])]
        let result = Self.build(rows, [Self.daemon(agents: ["live", "stopped"], sections: layout)])
        #expect(result.map(\.heading?.title) == [.section("First"), .other])
        #expect(Self.names(result[0]) == ["live", "stopped"])
        #expect(Self.names(result[1]) == ["deleted"])
    }

    @Test func headinglessDaemonIsUnheadedBlockWithAssistantPinned() {
        let hestia = PairedDaemon.hestia
        let rows = [Self.row("assistant", daemon: hestia, second: 1), Self.row("zeus", daemon: hestia, second: 9), Self.row("a")]
        let daemons = [
            Self.daemon(agents: ["a"], sections: [Self.section("A", "First", ["a"])]),
            Self.daemon(hestia, agents: ["assistant", "zeus"])
        ]
        let result = Self.build(rows, daemons)
        #expect(result.map(\.id) == [.section(daemonID: PairedDaemon.dionysus.id, sectionID: "A"), .other(daemonID: hestia.id)])
        #expect(result[1].heading == nil)
        #expect(Self.names(result[1]) == ["assistant", "zeus"])

        // No daemon headed: exactly the merged list handed in.
        let bare = Self.build(rows, [Self.daemon(agents: ["a"]), Self.daemon(hestia, agents: ["assistant", "zeus"])])
        #expect(bare == [ChatSection(id: .flat, heading: nil, rows: rows)])
    }

    @Test func headingsNameTheDaemonOnlyWithSeveralDaemons() {
        let hestia = PairedDaemon.hestia
        let layout = [Self.section("A", "Assistants", ["a"])]
        let one = Self.build([Self.row("a"), Self.row("z")], [Self.daemon(agents: ["a", "z"], sections: layout)])
        #expect(one.map(\.heading?.daemonName) == [nil, nil])

        let rows = [Self.row("a"), Self.row("z"), Self.row("a", daemon: hestia)]
        let two = Self.build(rows, [
            Self.daemon(agents: ["a", "z"], sections: layout), Self.daemon(hestia, agents: ["a"], sections: layout)
        ])
        #expect(two.map(\.heading?.daemonName) == [PairedDaemon.dionysus.name, PairedDaemon.dionysus.name, hestia.name])
        #expect(two.map(\.heading?.title) == [.section("Assistants"), .other, .section("Assistants")])
    }

    @Test func aLayoutChangeMovesTheRowAndKeepsSectionIDs() {
        let rows = [Self.row("a"), Self.row("b")]
        let agents = ["a", "b"]
        let before = Self.build(rows, [Self.daemon(agents: agents, sections: [Self.section("X", "One", ["a"]), Self.section("Y", "Two", ["b"])])])
        let after = Self.build(rows, [Self.daemon(agents: agents, sections: [Self.section("X", "One", ["a", "b"]), Self.section("Y", "Two")])])
        #expect(before.map(\.id) == [.section(daemonID: PairedDaemon.dionysus.id, sectionID: "X"), .section(daemonID: PairedDaemon.dionysus.id, sectionID: "Y")])
        #expect(after.map(\.id) == [.section(daemonID: PairedDaemon.dionysus.id, sectionID: "X")])
        #expect(Self.names(after[0]) == ["a", "b"])
        #expect(Set(after.map(\.id)).count == after.count)
    }

    @Test func aDaemonWithNoVisibleRowsEmitsNoSection() {
        let hestia = PairedDaemon.hestia
        let layout = [Self.section("A", "Assistants", ["a"])]
        let rows = [Self.row("a"), Self.row("z")]
        let headed = Self.daemon(agents: ["a", "z"], sections: layout)
        // Idle: a daemon with agents in sections but none of them visible, and one with no agents at all.
        let idle = Self.daemon(hestia, agents: ["b"], sections: [Self.section("B", "Other work", ["b"])])
        let result = Self.build(rows, [headed, idle])
        #expect(result.allSatisfy { !$0.rows.isEmpty })
        #expect(result.map(\.id) == [
            .section(daemonID: PairedDaemon.dionysus.id, sectionID: "A"), .other(daemonID: PairedDaemon.dionysus.id),
        ])

        // A headless idle daemon beside a headed one leaves no blank block either.
        let bare = Self.daemon(hestia, agents: [])
        let withBare = Self.build(rows, [headed, bare])
        #expect(withBare.allSatisfy { !$0.rows.isEmpty })
        #expect(withBare.map(\.id).count == 2)
    }

    @Test func rowsOfADaemonMissingFromTheFleetFollowAsATrailingFlatBlock() {
        let layout = [Self.section("A", "Assistants", ["a"])]
        let ghost = Self.row("ghost", daemon: .hestia)
        let rows = [Self.row("a"), ghost]
        let result = Self.build(rows, [Self.daemon(agents: ["a"], sections: layout)])
        #expect(result.map(\.id) == [.section(daemonID: PairedDaemon.dionysus.id, sectionID: "A"), .flat])
        #expect(result.last == ChatSection(id: .flat, heading: nil, rows: [ghost]))
        #expect(result.flatMap(Self.names).sorted() == ["a", "ghost"])
    }
}
