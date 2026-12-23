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

    // MARK: Dispatches a grid doesn't draw

    /// A model with `agents` in one section of `style`; a holds one attachable dispatch.
    private func dispatchModel(
        style: String?, agents: [String] = ["a"],
        preferences: LeoSidebarPreferences = .init(sectionsMigratedHosts: [.local])
    ) -> LeoSidebarModel {
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: "s1", name: "S", density: style == nil ? .rows : .tiles, styleRaw: style, agents: agents),
        ])
        let dispatch = LeoDispatch(id: "d1", name: "n", status: "running", callerAgent: "a", attachable: true)
        let model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(
                rows: agents.map(row), connectivity: .connected, generation: 1,
                dispatchChildren: ["a": [LeoDispatchNode(dispatch: dispatch, depth: 0)]],
                features: LeoDaemonFeatures(["dispatch_tree", "dispatch_attach"])
            ),
            preferencesStore: LeoInMemorySidebarPreferencesStore(preferences)
        )
        model.receiveSectionLayout(layout, for: .local)
        return model
    }

    @Test(arguments: ["", "chips", "focus"]) func aGridSectionSkipsDispatchesItDoesNotDraw(style: String) {
        #expect(dispatchModel(style: style).navigableItems(terminalIDs: []) == [item("a")])
    }

    @Test func aRowsSectionStillStepsThroughItsDispatches() {
        #expect(dispatchModel(style: nil).navigableItems(terminalIDs: [])
            == [item("a"), .dispatch(LeoDispatchRef(host: .local, id: "d1"))])
    }

    @Test func thePopoverHasASlotForAGridAgentWithDispatchesOnly() {
        #expect(dispatchModel(style: "chips", agents: ["a", "b"]).dispatchGridSlots
            == [LeoDispatchGridSlot(agent: id("a"), sectionID: "section:s1", style: .chips)])
        #expect(dispatchModel(style: nil).dispatchGridSlots.isEmpty)
    }

    @Test(arguments: [
        LeoSidebarPreferences(collapsed: [.local: ["section:s1"]], sectionsMigratedHosts: [.local]),
        LeoSidebarPreferences(collapsedMachines: [.local], sectionsMigratedHosts: [.local]),
    ])
    func aFoldedSectionOrMachineHasNoSlot(preferences: LeoSidebarPreferences) {
        #expect(dispatchModel(style: "chips", preferences: preferences).dispatchGridSlots.isEmpty)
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
        #expect(model.gridAgentIDs == [id("b"), id("c")])
    }

    @Test func chipsAndFocusMembersAreGridAgentsAndCompactMembersAreNot() {
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: "s1", name: "C", density: .tiles, styleRaw: "chips", agents: ["a"]),
            LeoAgentSection(id: "s2", name: "F", density: .tiles, styleRaw: "focus", agents: ["b", "c"]),
            LeoAgentSection(id: "s3", name: "K", density: .rows, styleRaw: "compact", agents: ["d"]),
            LeoAgentSection(id: "s4", name: "Folded", density: .tiles, styleRaw: "chips", agents: ["e"]),
        ])
        let store = LeoInMemorySidebarPreferencesStore(.init(collapsed: [.local: ["section:s4"]], sectionsMigratedHosts: [.local]))
        let model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(rows: ["a", "b", "c", "d", "e"].map(row), connectivity: .connected, generation: 1), preferencesStore: store
        )
        model.receiveSectionLayout(layout, for: .local)
        #expect(model.gridAgentIDs == [id("a"), id("b"), id("c")])
    }

    // MARK: Scroll targets

    @Test func aChipsOrFocusAgentScrollsToItsSectionsRow() {
        for style in ["chips", "focus"] {
            let section = LeoSidebarSection(
                id: "section:s1", title: "G", rows: [row("b")],
                user: LeoAgentSection(id: "s1", name: "G", density: .tiles, styleRaw: style, agents: ["b"])
            )
            #expect(LeoSidebarScrollTarget.id(for: row("b"), in: section) == AnyHashable(LeoTilesRowID(host: .local, sectionID: "section:s1")))
        }
        let compact = LeoSidebarSection(
            id: "section:s2", title: "K", rows: [row("a")],
            user: LeoAgentSection(id: "s2", name: "K", density: .rows, styleRaw: "compact", agents: ["a"])
        )
        #expect(LeoSidebarScrollTarget.id(for: row("a"), in: compact) == AnyHashable(item("a")))
    }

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

    // MARK: Focus order and keyboard

    /// A model with one Focus section, stored c, a, b and sorted by name, so the
    /// card (c) is last in the order the section sorts its members.
    private func focusModel(extra: [String] = []) -> LeoSidebarModel {
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: "f", name: "F", density: .tiles, styleRaw: "focus", sort: .name, agents: ["c", "a", "b"] + extra),
        ])
        let store = LeoInMemorySidebarPreferencesStore(.init(sectionsMigratedHosts: [.local]))
        let model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(rows: (["a", "b", "c"] + extra).map(row), connectivity: .connected, generation: 1), preferencesStore: store
        )
        model.receiveSectionLayout(layout, for: .local)
        return model
    }

    @Test func aFocusSectionDrawsTheCardFirstAndTheHelpersInSortOrder() {
        let section = focusModel().machineSections.flatMap(\.sections).first { $0.user?.id == "f" }
        #expect(section?.focusRow?.name == "c")
        #expect(section?.helperRows.map(\.name) == ["a", "b"])
        #expect(section?.displayRows.map(\.name) == ["c", "a", "b"])
    }

    @Test func otherStylesDrawRowsInTheOrderTheyHave() {
        let section = LeoSidebarSection(
            id: "section:t", title: "T", rows: [row("b"), row("a")], user: LeoAgentSection(id: "t", name: "T", density: .tiles, agents: ["a", "b"])
        )
        #expect(section.displayRows.map(\.name) == ["b", "a"])
        #expect(section.focusRow == nil)
    }

    @Test func theArrowKeysReachTheCardAndThenEveryHelper() {
        let model = focusModel()
        let items = model.navigableItems(terminalIDs: [])
        #expect(items == [item("c"), item("a"), item("b")])
        var visited = [items[0]]
        var current: LeoSidebarItemID? = items[0]
        while case .select(let next) = LeoSidebarKeyStep.outcome(from: current, direction: .down, items: items, tileAgents: model.gridAgentIDs) {
            visited.append(next)
            current = next
        }
        #expect(visited == items)
    }
}
