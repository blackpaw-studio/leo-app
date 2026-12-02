import LeoFeatures
import LeoKit
import Testing

@testable import Leo

struct AgentContextMenuTests {
    private func offering(
        agent: Agent? = Self.agent(),
        _ availability: MoveAvailability,
        appearance: Bool = true,
        layout: LeoSectionLayout? = nil
    ) -> AgentContextMenu.Offering {
        AgentContextMenu.Offering(agent: agent, availability: availability, supportsAppearance: appearance, layout: layout)
    }

    private static let layout = LeoSectionLayout(rev: 1, sections: [
        LeoAgentSection(id: "a", name: "Assistants", density: .tiles, agents: []),
        LeoAgentSection(id: "b", name: "Pinned", density: .rows, agents: ["zeus"]),
    ])

    private static func agent(moved: Bool = false) -> Agent {
        Agent(name: "zeus", status: .running, activity: .working, movedTo: moved ? "hestia" : nil)
    }

    @Test func anAgentTheDaemonNoLongerReportsGetsNoMenu() {
        #expect(offering(agent: nil, .hosts(["hestia"])).isEmpty)
    }

    @Test func aDaemonWithHostsOffersMoveCopyDuplicateAndAppearance() {
        let result = offering(.hosts(["hestia"]))
        #expect(result.moveHosts == ["hestia"])
        #expect(result.offersDuplicate)
        #expect(result.offersAppearance)
    }

    @Test func anAgentThatCannotMoveOffersOnlyAppearance() {
        let result = offering(agent: Self.agent(moved: true), .hosts(["hestia"]))
        #expect(result.moveHosts.isEmpty)
        #expect(!result.offersDuplicate)
        #expect(result.offersAppearance)
    }

    @Test func aDaemonWithoutMoveOrAppearanceOffersNothing() {
        #expect(offering(.unsupported, appearance: false).isEmpty)
    }

    @Test func duplicateOnlyHasNoHostSubmenus() {
        let result = offering(.duplicateOnly, appearance: false)
        #expect(result.moveHosts.isEmpty)
        #expect(result.offersDuplicate)
        #expect(!result.isEmpty)
    }

    @Test func sectionMenuListsSectionsAndRemove() {
        let result = offering(.unsupported, appearance: false, layout: Self.layout)
        #expect(result.sections.choices.map(\.name) == ["Assistants", "Pinned"])
        #expect(result.sections.offersRemove)
        #expect(!result.isEmpty)
    }

    @Test func noSectionMenuForOldDaemon() {
        let result = offering(.unsupported, appearance: false, layout: nil)
        #expect(result.sections.isEmpty)
        #expect(result.isEmpty)
    }

    @Test func noSectionMenuWhileTheDaemonIsDisconnected() {
        let result = AgentContextMenu.Offering(
            agent: Self.agent(), availability: .unsupported, supportsAppearance: false, layout: Self.layout, isConnected: false
        )
        #expect(result.sections.isEmpty)
    }
}
