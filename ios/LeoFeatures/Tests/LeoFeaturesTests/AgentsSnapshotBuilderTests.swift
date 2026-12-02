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
        #expect(result[0].density == .rows)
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
        #expect(result[0].density == .tiles)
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
}
