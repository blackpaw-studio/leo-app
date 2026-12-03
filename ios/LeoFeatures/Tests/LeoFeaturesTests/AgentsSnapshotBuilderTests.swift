import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// How the Agents tab splits each daemon's agents into sections.
struct AgentsSnapshotBuilderTests {
    private func daemon(
        _ daemon: PairedDaemon = .dionysus, agents: [String], layout: LeoSectionLayout? = nil
    ) -> AgentSection {
        AgentSection(
            daemon: daemon, connection: .connected, agents: agents.map { Agent(name: $0, status: .running) }, layout: layout
        )
    }

    private func layout(_ sections: [LeoAgentSection]) -> LeoSectionLayout { LeoSectionLayout(rev: 1, sections: sections) }

    @Test func aDaemonWithoutALayoutIsOneListSection() {
        let result = AgentsSnapshotBuilder.build([daemon(agents: ["zeus", "hera"])])
        #expect(result.map(\.id.key) == ["ungrouped"])
        #expect(result[0].agents.map(\.name) == ["zeus", "hera"])
        #expect(result[0].style == .rows)
        #expect(result[0].heading == nil)
    }

    @Test func tilesSectionYieldsGridSectionUnderDaemonHeader() {
        let sections = [LeoAgentSection.make("t", "Assistants", .tiles, agents: ["home", "health"])]
        let result = AgentsSnapshotBuilder.build([
            daemon(PairedDaemon.dionysus, agents: ["home", "health", "zeus"], layout: layout(sections)),
            daemon(PairedDaemon.hestia, agents: ["athena"]),
        ])
        #expect(result.map(\.id) == [
            .init(daemonID: PairedDaemon.dionysus.id, key: "section:t"),
            .init(daemonID: PairedDaemon.dionysus.id, key: "ungrouped"),
            .init(daemonID: PairedDaemon.hestia.id, key: "ungrouped"),
        ])
        #expect(result[0].style == .tiles)
        #expect(result[0].heading == .section("Assistants"))
        #expect(result[0].agents.map(\.name) == ["home", "health"])
        // The daemon header sits on each daemon's first sub-section only.
        #expect(result.map(\.header.showsDaemon) == [true, false, true])
        #expect(result[1].heading == .other)
        #expect(result[1].agents.map(\.name) == ["zeus"])
    }

    @Test func aSingleDaemonShowsNoDaemonHeader() {
        let sections = [LeoAgentSection.make("a", "Pinned", agents: ["zeus"])]
        let result = AgentsSnapshotBuilder.build([daemon(agents: ["zeus"], layout: layout(sections))])
        #expect(result.map(\.header.showsDaemon) == [false])
        #expect(result[0].header.hasContent)
    }

    @Test func sectionsKeepStoredOrderAndMemberOrder() {
        let sections = [
            LeoAgentSection.make("b", "Second", agents: ["c", "a"]),
            LeoAgentSection.make("a", "First", agents: ["b"]),
        ]
        let result = AgentsSnapshotBuilder.build([daemon(agents: ["a", "b", "c"], layout: layout(sections))])
        #expect(result.map(\.id.key) == ["section:b", "section:a"])
        #expect(result[0].agents.map(\.name) == ["c", "a"])
    }

    @Test func emptySectionsAndDeletedAgentsAreDropped() {
        let sections = [LeoAgentSection.make("e", "Empty"), LeoAgentSection.make("g", "Gone", agents: ["deleted"])]
        let result = AgentsSnapshotBuilder.build([daemon(agents: ["zeus"], layout: layout(sections))])
        #expect(result.map(\.id.key) == ["ungrouped"])
        // With no visible section, the rest needs no "Other" heading.
        #expect(result[0].heading == nil)
    }

    @Test func aDaemonWithNoAgentsStillShowsItsHeader() {
        let result = AgentsSnapshotBuilder.build([daemon(agents: []), daemon(PairedDaemon.hestia, agents: ["athena"])])
        #expect(result.map(\.id.daemonID) == [PairedDaemon.dionysus.id, PairedDaemon.hestia.id])
        #expect(result[0].agents.isEmpty)
        #expect(result[0].header.showsDaemon)
    }

    @Test func allSectionedAgentsLeaveNoUngroupedSection() {
        let sections = [LeoAgentSection.make("a", "Pinned", agents: ["zeus"])]
        let result = AgentsSnapshotBuilder.build([daemon(agents: ["zeus"], layout: layout(sections))])
        #expect(result.map(\.id.key) == ["section:a"])
    }

    @Test func aSectionsStyleIsCarriedThrough() {
        let section = LeoAgentSection(id: "s", name: "S", density: .tiles, styleRaw: "chips", agents: ["a"])
        let result = AgentsSnapshotBuilder.build([daemon(agents: ["a"], layout: layout([section]))])
        #expect(result[0].style == .chips)
        #expect(result[0].focus == nil)
    }

    @Test func aFocusSectionSplitsOffItsFirstManualMemberWhateverTheSort() {
        let section = LeoAgentSection(
            id: "s", name: "S", density: .tiles, styleRaw: "focus", sort: .activity, agents: ["a", "b", "c"]
        )
        let agents = [
            Agent(name: "a", status: .running, lastActivityAt: "2026-12-02T09:00:00Z"),
            Agent(name: "b", status: .running, lastActivityAt: "2026-12-02T10:00:00Z"),
            Agent(name: "c", status: .running, lastActivityAt: "2026-12-02T11:00:00Z"),
        ]
        let source = AgentSection(daemon: .dionysus, connection: .connected, agents: agents, layout: layout([section]))
        let result = AgentsSnapshotBuilder.build([source])[0]
        #expect(result.style == .focus)
        #expect(result.focus?.name == "a")
        #expect(result.helpers.map(\.name) == ["c", "b"])
    }

    @Test func theUngroupedBlockStaysRowsBesideAFocusSection() {
        let section = LeoAgentSection(id: "s", name: "S", density: .tiles, styleRaw: "focus", agents: ["a"])
        let result = AgentsSnapshotBuilder.build([daemon(agents: ["a", "z"], layout: layout([section]))])
        #expect(result.last?.style == .rows)
        #expect(result.last?.focus == nil)
    }
}

/// A section's members follow its sort; the stored order is only the manual one.
struct AgentsSnapshotBuilderSortTests {
    private func build(_ section: LeoAgentSection, _ agents: [Agent]) -> [String] {
        let daemon = AgentSection(
            daemon: .dionysus, connection: .connected, agents: agents,
            layout: LeoSectionLayout(rev: 1, sections: [section])
        )
        return AgentsSnapshotBuilder.build([daemon])[0].agents.map(\.name)
    }

    @Test func statusSortListsWorkingBeforeStopped() {
        let section = LeoAgentSection(id: "s", name: "S", density: .rows, sort: .status, agents: ["old", "busy"])
        let names = build(section, [
            Agent(name: "old", status: .stopped), Agent(name: "busy", status: .running, activity: .working),
        ])
        #expect(names == ["busy", "old"])
    }

    @Test func nameSortIsAlphabeticalWhateverTheStoredOrder() {
        let section = LeoAgentSection(id: "s", name: "S", density: .rows, sort: .name, agents: ["c", "b", "a"])
        #expect(build(section, ["a", "b", "c"].map { Agent(name: $0, status: .running) }) == ["a", "b", "c"])
    }

    @Test func manualSortKeepsTheStoredOrder() {
        let section = LeoAgentSection(id: "s", name: "S", density: .rows, sort: .manual, agents: ["c", "a", "b"])
        #expect(build(section, ["a", "b", "c"].map { Agent(name: $0, status: .running) }) == ["c", "a", "b"])
    }

    @Test func activitySortPutsNewestFirstAndNoTimeLast() {
        let section = LeoAgentSection(id: "s", name: "S", density: .rows, sort: .activity, agents: ["a", "b", "c"])
        let names = build(section, [
            Agent(name: "a", status: .running, lastActivityAt: "2026-12-02T10:00:00Z"),
            Agent(name: "b", status: .running),
            Agent(name: "c", status: .running, lastActivityAt: "2026-12-02T11:00:00Z"),
        ])
        #expect(names == ["c", "a", "b"])
    }

    @Test func createdSortUsesSpawnTime() {
        let section = LeoAgentSection(id: "s", name: "S", density: .rows, sort: .created, agents: ["a", "b"])
        let names = build(section, [
            Agent(name: "a", status: .running, spawnedAt: "2026-12-02T11:00:00Z"),
            Agent(name: "b", status: .running, spawnedAt: "2026-12-01T11:00:00Z"),
        ])
        #expect(names == ["b", "a"])
    }
}

struct AgentFromObservedTests {
    @Test func aSnapshotAgentSortsUnderCreatedWithoutASpawnEvent() throws {
        func observed(_ name: String, _ spawned: String) throws -> Agent {
            let json = #"{"name":"\#(name)","status":"running","spawned_at":"\#(spawned)"}"#
            return Agent(try JSONDecoder().decode(LeoObservedAgent.self, from: Data(json.utf8)))
        }
        let agents = [try observed("a", "2026-12-02T11:00:00Z"), try observed("b", "2026-12-01T11:00:00Z")]
        let section = LeoAgentSection(id: "s", name: "S", density: .rows, sort: .created, agents: ["a", "b"])
        let daemon = AgentSection(
            daemon: .dionysus, connection: .connected, agents: agents,
            layout: LeoSectionLayout(rev: 1, sections: [section])
        )
        #expect(AgentsSnapshotBuilder.build([daemon])[0].agents.map(\.name) == ["b", "a"])
    }
}
