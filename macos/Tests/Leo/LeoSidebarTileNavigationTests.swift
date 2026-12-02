import Testing

@testable import Ghostty
@testable import LeoKit

/// Tile agents have no list row of their own, so the sidebar steps through
/// them itself: arrow keys, the selection the list writes back, and where a
/// scroll to one lands.
@MainActor struct LeoSidebarTileNavigationTests {
    private func id(_ name: String) -> LeoAgentRow.ID { LeoAgentRow.ID(host: .local, name: name) }
    private func item(_ name: String) -> LeoSidebarItemID { .agent(id(name)) }

    private func row(_ name: String) -> LeoAgentRow {
        LeoAgentRow(host: .local, name: name, template: nil, status: .running, activity: .idle, actionDetail: nil)
    }

    // MARK: Arrow keys

    private let items: [LeoSidebarItemID] = [.agent(.init(host: .local, name: "a")), .agent(.init(host: .local, name: "b")),
                                              .agent(.init(host: .local, name: "c")), .agent(.init(host: .local, name: "d"))]
    private var tiles: Set<LeoAgentRow.ID> { [id("b"), id("c")] }

    @Test func downStepsIntoAndThroughTilesThenOut() {
        #expect(LeoSidebarKeyStep.outcome(from: item("a"), direction: .down, items: items, tileAgents: tiles) == .select(item("b")))
        #expect(LeoSidebarKeyStep.outcome(from: item("b"), direction: .down, items: items, tileAgents: tiles) == .select(item("c")))
        #expect(LeoSidebarKeyStep.outcome(from: item("c"), direction: .down, items: items, tileAgents: tiles) == .select(item("d")))
    }

    @Test func upStepsIntoAndThroughTilesThenOut() {
        #expect(LeoSidebarKeyStep.outcome(from: item("d"), direction: .up, items: items, tileAgents: tiles) == .select(item("c")))
        #expect(LeoSidebarKeyStep.outcome(from: item("c"), direction: .up, items: items, tileAgents: tiles) == .select(item("b")))
        #expect(LeoSidebarKeyStep.outcome(from: item("b"), direction: .up, items: items, tileAgents: tiles) == .select(item("a")))
    }

    @Test func theListKeepsItsKeysWhenNoTileIsInvolved() {
        #expect(LeoSidebarKeyStep.outcome(from: item("a"), direction: .down, items: items, tileAgents: []) == .passThrough)
        #expect(LeoSidebarKeyStep.outcome(from: item("d"), direction: .up, items: items, tileAgents: [id("a")]) == .passThrough)
        #expect(LeoSidebarKeyStep.outcome(from: nil, direction: .down, items: items, tileAgents: tiles) == .passThrough)
        #expect(LeoSidebarKeyStep.outcome(from: item("zz"), direction: .down, items: items, tileAgents: tiles) == .passThrough)
    }

    @Test func aTileAtTheEndOfTheListSwallowsTheKey() {
        let tileLast: Set<LeoAgentRow.ID> = [id("d"), id("a")]
        #expect(LeoSidebarKeyStep.outcome(from: item("d"), direction: .down, items: items, tileAgents: tileLast) == .stay)
        #expect(LeoSidebarKeyStep.outcome(from: item("a"), direction: .up, items: items, tileAgents: tileLast) == .stay)
    }

    // MARK: The list's write-back

    @Test func aNilWriteBackIsIgnoredWhileATileAgentIsSelected() {
        #expect(!LeoSidebarSelection.shouldApplyListWrite(nil, current: item("b"), tileAgents: tiles))
        #expect(LeoSidebarSelection.shouldApplyListWrite(nil, current: item("a"), tileAgents: tiles), "a normal row's deselection stands")
        #expect(LeoSidebarSelection.shouldApplyListWrite(nil, current: nil, tileAgents: tiles))
        #expect(LeoSidebarSelection.shouldApplyListWrite(item("d"), current: item("b"), tileAgents: tiles), "a real selection always applies")
    }

    @Test func aWriteWhileAnAgentRowIsPressedOrDraggedIsIgnored() {
        // The list selects the row under the pointer as a press moves and as the
        // drag starts: a drag moves the agent, it doesn't select it (or a neighbor).
        #expect(!LeoSidebarSelection.shouldApplyListWrite(item("d"), current: item("a"), tileAgents: tiles, isPressingAgent: true))
        #expect(!LeoSidebarSelection.shouldApplyListWrite(nil, current: item("a"), tileAgents: tiles, isPressingAgent: true))
        #expect(LeoSidebarSelection.shouldApplyListWrite(item("d"), current: item("a"), tileAgents: tiles, isPressingAgent: false))
    }

    @Test func tileAgentsAreTheMembersOfOpenTilesSections() {
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: "s1", name: "T", density: .tiles, agents: ["b", "c"]),
            LeoAgentSection(id: "s2", name: "R", density: .rows, agents: ["a"]),
            LeoAgentSection(id: "s3", name: "Folded", density: .tiles, agents: ["d"]),
        ])
        let store = LeoInMemorySidebarPreferencesStore(.init(collapsed: [.local: ["section:s3"]], sectionsMigratedHosts: [.local]))
        let model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(rows: ["a", "b", "c", "d"].map(row), connectivity: .connected, generation: 1), preferencesStore: store
        )
        model.receiveSectionLayout(layout, for: .local)
        #expect(model.tileAgentIDs == [id("b"), id("c")])
    }

    // MARK: Scroll targets

    @Test func aTileScrollsToItsSectionsRowAndAPlainRowToItself() {
        let tilesSection = LeoSidebarSection(
            id: "section:s1", title: "T", rows: [row("b")], user: LeoAgentSection(id: "s1", name: "T", density: .tiles, agents: ["b"])
        )
        let rowsSection = LeoSidebarSection(id: "running", title: "Running", rows: [row("a")])
        #expect(LeoSidebarScrollTarget.id(for: row("b"), in: tilesSection) == AnyHashable(LeoTilesRowID(host: .local, sectionID: "section:s1")))
        #expect(LeoSidebarScrollTarget.id(for: row("a"), in: rowsSection) == AnyHashable(item("a")))
    }

    @Test func closingTerminalsLandsOnATileAgentsRow() {
        let tilesSection = LeoSidebarSection(
            id: "section:s1", title: "T", rows: [row("b")], user: LeoAgentSection(id: "s1", name: "T", density: .tiles, agents: ["b"])
        )
        let rowsSection = LeoSidebarSection(id: "running", title: "Running", rows: [row("a")])
        #expect(LeoTerminalsSectionExit.landing(selectedAgent: id("b"), in: [rowsSection, tilesSection])
                == .tilesRow(LeoTilesRowID(host: .local, sectionID: "section:s1")))
        #expect(LeoTerminalsSectionExit.landing(selectedAgent: id("a"), in: [rowsSection, tilesSection]) == .row(item("a")))
    }
}
