import Testing

@testable import Ghostty
@testable import LeoKit

/// A grid section draws no dispatch rows, so an open dispatch is drawn and
/// stepped from as its agent.
@MainActor struct LeoGridDispatchSelectionTests {
    private let ref = LeoDispatchRef(host: .local, id: "d1")

    private func id(_ name: String) -> LeoAgentRow.ID { LeoAgentRow.ID(host: .local, name: name) }
    private func item(_ name: String) -> LeoSidebarItemID { .agent(id(name)) }

    /// Agents a and b in one section; a has one attachable dispatch, which is open.
    private func fixture(grid: Bool) -> (model: LeoSidebarModel, terminals: LeoWindowTerminals) {
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: "s1", name: "S", density: grid ? .tiles : .rows, agents: ["a", "b"]),
        ])
        let rows = ["a", "b"].map {
            LeoAgentRow(host: .local, name: $0, template: nil, status: .running, activity: .idle, actionDetail: nil)
        }
        let dispatch = LeoDispatch(id: "d1", name: "n", status: "running", callerAgent: "a", attachable: true)
        let model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(
                rows: rows, connectivity: .connected, generation: 1,
                dispatchChildren: ["a": [LeoDispatchNode(dispatch: dispatch, depth: 0)]],
                features: LeoDaemonFeatures(["dispatch_tree", "dispatch_attach"])
            ),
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

    @Test(arguments: [true, false]) func hidingSubagentsDropsOnlyADispatchItHides(grid: Bool) {
        let (model, terminals) = fixture(grid: grid)
        model.toggleHideSubagents()
        #expect(LeoSidebarSelection.current(model: model, terminals: terminals) == (grid ? .dispatch(ref) : item("a")))
    }
}
