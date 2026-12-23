import Testing

@testable import Ghostty
@testable import LeoKit

/// A grid section draws no dispatch rows, so an open dispatch is drawn and
/// stepped from as its agent.
@MainActor struct LeoGridDispatchSelectionTests {
    private let ref = LeoDispatchRef(host: .local, id: "d1")

    private func id(_ name: String) -> LeoAgentRow.ID { LeoAgentRow.ID(host: .local, name: name) }
    private func item(_ name: String) -> LeoSidebarItemID { .agent(id(name)) }

    private func layout(grid: Bool, rev: Int) -> LeoSectionLayout {
        LeoSectionLayout(rev: rev, sections: [
            LeoAgentSection(id: "s1", name: "S", density: grid ? .tiles : .rows, agents: ["a", "b"]),
        ])
    }

    private func rows(attentionOfA: LeoAttentionBadge? = nil) -> [LeoAgentRow] {
        ["a", "b"].map {
            LeoAgentRow(
                host: .local, name: $0, template: nil, status: .running, activity: .idle, actionDetail: nil,
                attention: $0 == "a" ? attentionOfA : nil
            )
        }
    }

    /// `a` has one attachable dispatch.
    private func snapshot(_ rows: [LeoAgentRow], generation: Int) -> LeoSidebarSnapshot {
        let dispatch = LeoDispatch(id: "d1", name: "n", status: "running", callerAgent: "a", attachable: true)
        return LeoSidebarSnapshot(
            rows: rows, connectivity: .connected, generation: generation,
            dispatchChildren: ["a": [LeoDispatchNode(dispatch: dispatch, depth: 0)]],
            features: LeoDaemonFeatures(["dispatch_tree", "dispatch_attach"])
        )
    }

    /// Agents a and b in one section; a's dispatch is open.
    private func fixture(grid: Bool) -> (model: LeoSidebarModel, terminals: LeoWindowTerminals) {
        let rows = rows()
        let layout = layout(grid: grid, rev: 1)
        let model = LeoSidebarModel(
            snapshot: snapshot(rows, generation: 1),
            preferencesStore: LeoInMemorySidebarPreferencesStore(.init(sectionsMigratedHosts: [.local]))
        )
        model.receiveSectionLayout(layout, for: .local)
        let terminals = LeoWindowTerminals()
        LeoSidebarSelection.select(.dispatch(ref), model: model, terminals: terminals)
        return (model, terminals)
    }

    @Test func theRingStaysOnTheAgentOfAnOpenGridDispatch() {
        let (model, terminals) = fixture(grid: true)
        #expect(LeoSidebarSelection.current(model: model, terminals: terminals) == .dispatch(ref), "the dispatch stays open")
        #expect(LeoSidebarSelection.drawnItem(model: model, terminals: terminals) == item("a"))
    }

    @Test func aRowsSectionDrawsTheDispatchRow() {
        let (model, terminals) = fixture(grid: false)
        #expect(LeoSidebarSelection.drawnItem(model: model, terminals: terminals) == .dispatch(ref))
    }

    @Test func downFromAnOpenGridDispatchGoesToTheNextAgent() {
        let (model, terminals) = fixture(grid: true)
        let outcome = LeoSidebarKeyStep.outcome(
            from: LeoSidebarSelection.drawnItem(model: model, terminals: terminals), direction: .down,
            items: model.navigableItems(terminalIDs: []), tileAgents: model.gridAgentIDs
        )
        #expect(outcome == .select(item("b")))
    }

    @Test func nextRowFromAnOpenGridDispatchGoesToTheNextAgent() {
        let (model, terminals) = fixture(grid: true)
        #expect(LeoRowCommands.perform(.next, model: model, terminals: terminals, from: LeoWindowID()))
        #expect(LeoSidebarSelection.current(model: model, terminals: terminals) == item("b"))
    }

    @Test func theListsNilWriteDoesNotClearAnOpenGridDispatch() {
        let (model, terminals) = fixture(grid: true)
        #expect(!LeoSidebarSelection.shouldApplyListWrite(
            nil, current: LeoSidebarSelection.drawnItem(model: model, terminals: terminals), tileAgents: model.gridAgentIDs
        ))
    }

    /// Ways an agent leaves the grid, after which its collapsed subagents
    /// leave no row to draw the open dispatch.
    enum Exit: CaseIterable { case needsYou, rowsSection }

    @Test(arguments: Exit.allCases) func leavingTheGridWithSubagentsHiddenKeepsTheAgentSelected(_ exit: Exit) {
        let (model, terminals) = fixture(grid: true)
        model.toggleHideSubagents()
        switch exit {
        case .needsYou: model.receive(snapshot(rows(attentionOfA: .needsInput), generation: 2), for: .local)
        case .rowsSection: model.receiveSectionLayout(layout(grid: false, rev: 2), for: .local)
        }
        #expect(LeoSidebarSelection.current(model: model, terminals: terminals) == .dispatch(ref), "the dispatch stays open")
        #expect(LeoSidebarSelection.drawnItem(model: model, terminals: terminals) == item("a"))
        #expect(LeoSidebarSelection.listSelection(model: model, terminals: terminals) == item("a"))

        // The list writes nil when the row it had selected is gone.
        LeoSidebarSelection.applyListWrite(nil, model: model, terminals: terminals)
        #expect(LeoSidebarSelection.current(model: model, terminals: terminals) == .dispatch(ref))

        // Next to a tile the sidebar takes ↓; between rows the list steps from its selection.
        let down = LeoSidebarKeyStep.outcome(
            from: LeoSidebarSelection.drawnItem(model: model, terminals: terminals), direction: .down,
            items: model.navigableItems(terminalIDs: []), tileAgents: model.gridAgentIDs
        )
        #expect(down == (exit == .needsYou ? .select(item("b")) : .passThrough))

        #expect(LeoRowCommands.perform(.next, model: model, terminals: terminals, from: LeoWindowID()))
        #expect(LeoSidebarSelection.current(model: model, terminals: terminals) == item("b"))
    }

    @Test(arguments: [true, false]) func hidingSubagentsDropsOnlyADispatchItHides(grid: Bool) {
        let (model, terminals) = fixture(grid: grid)
        model.toggleHideSubagents()
        #expect(LeoSidebarSelection.current(model: model, terminals: terminals) == (grid ? .dispatch(ref) : item("a")))
    }
}
