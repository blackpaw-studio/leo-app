import LeoKit
import Testing

@testable import LeoFeatures

/// What the long-press menu offers for sections.
struct AgentSectionMenuTests {
    private let layout = LeoSectionLayout(rev: 2, sections: [
        .make("a", "Assistants", .tiles, agents: ["home"]), .make("b", "Pinned", agents: ["zeus"]), .make("c", "Empty"),
    ])

    private func menu(_ name: String?, _ layout: LeoSectionLayout?, isConnected: Bool = true) -> AgentSectionMenu {
        AgentSectionMenu(agent: name.map { Agent(name: $0, status: .running) }, layout: layout, isConnected: isConnected)
    }

    @Test func sectionMenuListsSectionsAndRemove() {
        let result = menu("zeus", layout)
        #expect(result.choices.map(\.name) == ["Assistants", "Pinned", "Empty"])
        #expect(result.choices.map(\.isCurrent) == [false, true, false])
        #expect(result.offersRemove)
        #expect(!result.isEmpty)
    }

    @Test func anAgentInNoSectionIsOfferedNoRemove() {
        let result = menu("hera", layout)
        #expect(result.choices.count == 3)
        #expect(result.choices.allSatisfy { !$0.isCurrent })
        #expect(!result.offersRemove)
    }

    @Test func noSectionMenuForOldDaemon() {
        #expect(menu("zeus", nil).isEmpty)
    }

    @Test func aLayoutWithNoSectionsOffersNothing() {
        #expect(menu("zeus", .empty).isEmpty)
    }

    @Test func anAgentTheDaemonNoLongerReportsGetsNoSectionMenu() {
        #expect(menu(nil, layout).isEmpty)
    }

    @Test func aMovedAgentsDormantRecordGetsNoSectionMenu() {
        let moved = AgentSectionMenu(agent: Agent(name: "zeus", status: .stopped, movedTo: "hestia"), layout: layout, isConnected: true)
        #expect(moved.isEmpty)
    }

    @Test func aDisconnectedDaemonOffersNoSectionMenu() {
        // A write could not reach it, and the layout shown may be stale.
        #expect(menu("zeus", layout, isConnected: false).isEmpty)
    }
}
