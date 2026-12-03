import Testing

@testable import Ghostty
@testable import LeoKit

/// B-438: a section header takes a drop only from a section drag this app
/// started; anything else dropped on it is refused.
@MainActor struct LeoSidebarSectionDragTests {
    @Test func dropRejectedWithoutAnInAppSectionDrag() {
        let drags = LeoSidebarSectionDrags()
        #expect(!drags.isDragging)
        #expect(drags.draggedKey(forPayload: "agents") == nil)
    }

    @Test func onlyTheCurrentDragsPayloadIsAccepted() {
        let drags = LeoSidebarSectionDrags()
        let first = drags.begin(LeoSidebarSectionOrder.terminals)
        let second = drags.begin(LeoSidebarSectionOrder.agents)
        #expect(drags.draggedKey(forPayload: first) == nil, "an older drag's payload")
        #expect(drags.draggedKey(forPayload: LeoSidebarSectionOrder.agents) == nil, "a bare key, as another app could send")
        #expect(drags.draggedKey(forPayload: second) == LeoSidebarSectionOrder.agents)
    }

    @Test func aDropEndsTheDrag() {
        let drags = LeoSidebarSectionDrags()
        let payload = drags.begin(LeoSidebarSectionOrder.terminals)
        drags.end()
        #expect(!drags.isDragging)
        #expect(drags.draggedKey(forPayload: payload) == nil)
    }

    @Test func aSessionThatEndsWithoutADropClearsTheDrag() {
        let drags = LeoSidebarSectionDrags()
        let payload = drags.begin(LeoSidebarSectionOrder.terminals)
        drags.sessionEnded(payload: payload)
        #expect(!drags.isDragging)
    }

    @Test func theEndOfAnOlderSessionLeavesTheNewerDragAlone() {
        let drags = LeoSidebarSectionDrags()
        let older = drags.begin(LeoSidebarSectionOrder.terminals)
        let newer = drags.begin(LeoSidebarSectionOrder.agents)
        drags.sessionEnded(payload: older)
        #expect(drags.draggedKey(forPayload: newer) == LeoSidebarSectionOrder.agents)
    }
}

/// Dropping agents and user-section headers on the sidebar's sections.
@MainActor struct LeoSectionDropTests {
    private static let s1 = "11111111-1111-1111-1111-111111111111"
    private static let s2 = "22222222-2222-2222-2222-222222222222"
    private static let s3 = "33333333-3333-3333-3333-333333333333"

    private let layout = LeoSectionLayout(rev: 1, sections: [
        LeoAgentSection(id: s1, name: "One", density: .rows, agents: ["a", "b", "c"]),
        LeoAgentSection(id: s2, name: "Two", density: .tiles, agents: ["d"]),
        LeoAgentSection(id: s3, name: "Three", density: .rows, agents: []),
    ])

    private func id(_ name: String, host: LeoHostID = .local) -> LeoAgentRow.ID { LeoAgentRow.ID(host: host, name: name) }

    @Test func dropOnAnAutomaticGroupRemovesTheAgentFromItsSection() {
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .automaticGroup(host: .local), layout: layout) == .removeAgent("a"))
        #expect(LeoSectionDrop.operation(dragged: .agent(id("loose")), target: .automaticGroup(host: .local), layout: layout) == nil,
                "an agent in no section has nothing to leave")
    }

    @Test func aCrossHostDropIsRejected() {
        let far = id("a", host: .remote("box"))
        #expect(LeoSectionDrop.operation(dragged: .agent(far), target: .member(host: .local, sectionID: Self.s2, index: 0), layout: layout) == nil)
        #expect(LeoSectionDrop.operation(dragged: .agent(far), target: .sectionHeader(host: .local, sectionID: Self.s2), layout: layout) == nil)
        #expect(LeoSectionDrop.operation(dragged: .agent(far), target: .automaticGroup(host: .local), layout: layout) == nil)
        #expect(LeoSectionDrop.operation(dragged: .section(host: .remote("box"), id: Self.s1), target: .sectionHeader(host: .local, sectionID: Self.s2), layout: layout) == nil)
    }

    @Test func headerDropBetweenUserSectionsEmitsMoveSection() {
        // One dragged below Two: it takes Two's slot from above, i.e. lands after it.
        #expect(LeoSectionDrop.operation(dragged: .section(host: .local, id: Self.s1), target: .sectionHeader(host: .local, sectionID: Self.s2), layout: layout)
                == .moveSection(id: Self.s1, toIndex: 2))
        // Three dragged onto One: lands before it.
        #expect(LeoSectionDrop.operation(dragged: .section(host: .local, id: Self.s3), target: .sectionHeader(host: .local, sectionID: Self.s1), layout: layout)
                == .moveSection(id: Self.s3, toIndex: 0))
        #expect(LeoSectionDrop.operation(dragged: .section(host: .local, id: Self.s1), target: .sectionHeader(host: .local, sectionID: Self.s1), layout: layout) == nil)
    }

    @Test func dropOnALaterRowInTheSameSectionTakesItsSlotAndAnEarlierOneLandsBefore() {
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .member(host: .local, sectionID: Self.s1, index: 2), layout: layout)
                == .moveAgent("a", toSection: Self.s1, index: 3))
        #expect(LeoSectionDrop.operation(dragged: .agent(id("c")), target: .member(host: .local, sectionID: Self.s1, index: 0), layout: layout)
                == .moveAgent("c", toSection: Self.s1, index: 0))
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .member(host: .local, sectionID: Self.s2, index: 0), layout: layout)
                == .moveAgent("a", toSection: Self.s2, index: 0))
    }

    /// `layout` with `section` sorted by `sort`.
    private func sorted(_ section: String, _ sort: LeoSectionSort) -> LeoSectionLayout {
        LeoSectionLayout(rev: layout.rev, sections: layout.sections.map { $0.id == section ? LeoAgentSection(id: $0.id, name: $0.name, density: $0.density, sort: sort, agents: $0.agents) : $0 })
    }

    @Test func reorderInASortedSectionReordersTheOrderShown() {
        // Stored a, b, c; shown c, a, b. "a" dropped on "b" (shown slot 2) lands after it.
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .member(host: .local, sectionID: Self.s1, index: 2), layout: sorted(Self.s1, .name), shown: { _ in ["c", "a", "b"] })
                == .reorderSorted(id: Self.s1, agent: "a", toIndex: 3, shown: ["c", "a", "b"]))
        // "b" dropped on "c" (shown slot 0) lands before it.
        #expect(LeoSectionDrop.operation(dragged: .agent(id("b")), target: .member(host: .local, sectionID: Self.s1, index: 0), layout: sorted(Self.s1, .name), shown: { _ in ["c", "a", "b"] })
                == .reorderSorted(id: Self.s1, agent: "b", toIndex: 0, shown: ["c", "a", "b"]))
    }

    @Test func droppingASortedMemberOnItselfDoesNotSwitchToManual() {
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .member(host: .local, sectionID: Self.s1, index: 1), layout: sorted(Self.s1, .name), shown: { _ in ["c", "a", "b"] }) == nil)
    }

    @Test func aMemberNotShownIsNotReordered() {
        // "a" is stored but lifted out (Needs You): the drop just re-adds it, keeping the sort.
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .member(host: .local, sectionID: Self.s1, index: 0), layout: sorted(Self.s1, .name), shown: { _ in ["b", "c"] })
                == .moveAgent("a", toSection: Self.s1, index: nil))
    }

    @Test func crossSectionDropOnASortedMemberAppendsAndKeepsTheSort() {
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .member(host: .local, sectionID: Self.s2, index: 0), layout: sorted(Self.s2, .status), shown: { _ in ["d"] })
                == .moveAgent("a", toSection: Self.s2, index: nil))
    }

    @Test func anUnknownSortCountsAsManual() {
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .member(host: .local, sectionID: Self.s1, index: 2), layout: sorted(Self.s1, .unknown("rank")))
                == .moveAgent("a", toSection: Self.s1, index: 3))
    }

    @Test func dropOnAHeaderAppendsAndNoLayoutDoesNothing() {
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .sectionHeader(host: .local, sectionID: Self.s3), layout: layout)
                == .moveAgent("a", toSection: Self.s3, index: nil))
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a")), target: .sectionHeader(host: .local, sectionID: Self.s3), layout: nil) == nil)
    }

    // MARK: Focus card

    private static let f = "44444444-4444-4444-4444-444444444444"

    private var focusLayout: LeoSectionLayout {
        LeoSectionLayout(rev: 1, sections: layout.sections + [
            LeoAgentSection(id: Self.f, name: "Focus", density: .tiles, styleRaw: "focus", sort: .activity, agents: ["x", "y", "z"]),
        ])
    }

    @Test func aCardDropInASectionSortedByActivityMakesTheAgentFocusAndKeepsTheSort() {
        let op = LeoSectionDrop.operation(
            dragged: .agent(id("z")), target: .focusCard(host: .local, sectionID: Self.f), layout: focusLayout, shown: { _ in ["y", "z"] }
        )
        #expect(op == .makeFocus(id: Self.f, agent: "z"))
        let applied = try? focusLayout.applying(op!)
        #expect(applied?.sections.last?.agents == ["z", "x", "y"])
        #expect(applied?.sections.last?.sort == .activity)
    }

    @Test func aCardDropFromAnotherSectionMovesTheAgentInAsFocus() {
        let op = LeoSectionDrop.operation(dragged: .agent(id("a")), target: .focusCard(host: .local, sectionID: Self.f), layout: focusLayout)
        #expect(op == .makeFocus(id: Self.f, agent: "a"))
        let applied = try? focusLayout.applying(op!)
        #expect(applied?.sections.last?.agents == ["a", "x", "y", "z"])
        #expect(applied?.sections.first?.agents == ["b", "c"])
    }

    @Test func aDropOnTheCardOfItsOwnFocusAgentOrAnotherMachinesAgentDoesNothing() {
        #expect(LeoSectionDrop.operation(dragged: .agent(id("x")), target: .focusCard(host: .local, sectionID: Self.f), layout: focusLayout) == nil)
        #expect(LeoSectionDrop.operation(dragged: .agent(id("a", host: .remote("m"))), target: .focusCard(host: .local, sectionID: Self.f), layout: focusLayout) == nil)
        #expect(LeoSectionDrop.operation(dragged: .section(host: .local, id: Self.s1), target: .focusCard(host: .local, sectionID: Self.f), layout: focusLayout) == nil)
    }

    @Test func aDropOnAHelperTileBehavesAsOnTiles() {
        // Sorted by activity, shown card-first as y, z: dropping z on y (slot 0) is a reorder.
        #expect(LeoSectionDrop.operation(dragged: .agent(id("z")), target: .member(host: .local, sectionID: Self.f, index: 0), layout: focusLayout, shown: { _ in ["y", "z"] })
                == .reorderSorted(id: Self.f, agent: "z", toIndex: 0, shown: ["y", "z"]))
    }
}
