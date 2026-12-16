import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// Per-section Hide Stopped on the Agents tab: what the builder hides, the
/// row that reveals it, and where that row sits in the layout.
struct AgentsHideStoppedTests {
    private static let dionysus = PairedDaemon.dionysus.id
    private static let sectionID = AgentsListSection.ID(daemonID: dionysus, key: "section:s")

    private static func stopped(_ name: String, attention: LeoAttentionState? = nil, movedTo: String? = nil) -> Agent {
        Agent(name: name, status: .stopped, attention: attention.map { LeoAttentionSignal(state: $0, revision: 1) }, movedTo: movedTo)
    }

    private static func running(_ name: String) -> Agent { Agent(name: name, status: .running) }

    private static func build(
        _ agents: [Agent], hide: Bool? = true, style: LeoSectionDensity = .rows, styleRaw: String? = nil,
        stored: [String]? = nil, selected: String? = nil, revealed: Set<AgentsListSection.ID> = [], unread: Set<String> = []
    ) -> [AgentsListSection] {
        let section = LeoAgentSection(
            id: "s", name: "S", density: style, styleRaw: styleRaw, hideStopped: hide, agents: stored ?? agents.map(\.name)
        )
        let daemon = AgentSection(
            daemon: .dionysus, connection: .connected, agents: agents, layout: LeoSectionLayout(rev: 1, sections: [section])
        )
        return AgentsSnapshotBuilder.build(
            [daemon], selected: selected.map { AgentRef(daemonID: dionysus, name: $0) }, revealed: revealed,
            unread: Set(unread.map { AgentRef(daemonID: dionysus, name: $0) })
        )
    }

    // MARK: builder

    @Test func hidesStoppedAgentsAndCountsThem() throws {
        let block = try #require(Self.build([Self.running("a"), Self.stopped("b"), Self.running("c"), Self.stopped("d")]).first)
        #expect(block.agents.map(\.name) == ["a", "c"])
        #expect(block.stoppedCount == 2)
        #expect(!block.isStoppedRevealed)
    }

    @Test(arguments: [false, nil] as [Bool?])
    func aSectionWithoutTheFlagKeepsEveryAgent(hide: Bool?) throws {
        let block = try #require(Self.build([Self.running("a"), Self.stopped("b")], hide: hide).first)
        #expect(block.agents.map(\.name) == ["a", "b"])
        #expect(block.stoppedCount == 0)
    }

    @Test func revealedShowsThemAndKeepsTheCountForTheHideRow() throws {
        let block = try #require(Self.build([Self.running("a"), Self.stopped("b")], revealed: [Self.sectionID]).first)
        #expect(block.agents.map(\.name) == ["a", "b"])
        #expect(block.stoppedCount == 1)
        #expect(block.isStoppedRevealed)
    }

    @Test func theSelectedAgentStaysShownAndIsNotCounted() throws {
        let block = try #require(Self.build([Self.running("a"), Self.stopped("b"), Self.stopped("c")], selected: "b").first)
        #expect(block.agents.map(\.name) == ["a", "b"])
        #expect(block.stoppedCount == 1)
    }

    @Test func aMovedAgentIsHidden() throws {
        let block = try #require(Self.build([Self.running("a"), Self.stopped("b", movedTo: "nas")]).first)
        #expect(block.agents.map(\.name) == ["a"])
        #expect(block.stoppedCount == 1)
    }

    @Test(arguments: [LeoAttentionState.finished, .needsInput, .errored])
    func aStoppedAgentWithAnAttentionSignalStaysShown(state: LeoAttentionState) throws {
        let block = try #require(Self.build([Self.running("a"), Self.stopped("b", attention: state)]).first)
        #expect(block.agents.map(\.name) == ["a", "b"])
        #expect(block.stoppedCount == 0)
    }

    @Test func anUnreadStoppedAgentStaysShownAndIsNotCounted() throws {
        let block = try #require(Self.build([Self.running("a"), Self.stopped("b"), Self.stopped("c")], unread: ["b"]).first)
        #expect(block.agents.map(\.name) == ["a", "b"])
        #expect(block.stoppedCount == 1)
    }

    @Test func aSectionOfOnlyStoppedAgentsKeepsItsBlock() throws {
        let result = Self.build([Self.stopped("a"), Self.stopped("b")])
        let block = try #require(result.first)
        #expect(result.count == 1)
        #expect(block.agents.isEmpty)
        #expect(block.stoppedCount == 2)
        #expect(block.heading == .section("S"))
    }

    @Test func focusPicksTheCardFromTheShownAgents() throws {
        let block = try #require(Self.build(
            [Self.stopped("boss"), Self.running("x"), Self.running("y")], style: .tiles, styleRaw: "focus"
        ).first)
        #expect(block.focus?.name == "x")
        #expect(block.helpers.map(\.name) == ["y"])
    }

    // MARK: layout

    @Test func theStoppedRowIsItsOwnTrailingSectionInEveryStyle() {
        for (density, raw) in [(LeoSectionDensity.rows, ""), (.tiles, ""), (.rows, "compact"), (.tiles, "chips")] {
            let plan = AgentsLayoutPlan.sections(for: Self.build([Self.running("a"), Self.stopped("b")], style: density, styleRaw: raw))
            #expect(plan.last?.kind == .stoppedRow)
            #expect(plan.last?.id == Self.sectionID.stopped)
            #expect(plan.last?.items == [.stopped(Self.sectionID)])
            #expect(plan.last?.refs.isEmpty == true)
            #expect(plan.last?.showsHeader == false)
        }
    }

    @Test func theStoppedRowFollowsAFocusBlocksHelpers() {
        let plan = AgentsLayoutPlan.sections(for: Self.build(
            [Self.running("a"), Self.running("b"), Self.stopped("c")], style: .tiles, styleRaw: "focus"
        ))
        #expect(plan.map(\.kind) == [.focusHero, .focusHelpers, .stoppedRow])
    }

    @Test func noStoppedAgentsMeansNoStoppedRow() {
        let plan = AgentsLayoutPlan.sections(for: Self.build([Self.running("a")]))
        #expect(plan.map(\.kind) == [.list])
    }

    @Test func anAllHiddenSectionStillKeepsItsHeaderAndRow() {
        let plan = AgentsLayoutPlan.sections(for: Self.build([Self.stopped("a")]))
        #expect(plan.map(\.kind) == [.list, .stoppedRow])
        #expect(plan[0].showsHeader)
        #expect(plan[0].items.isEmpty)
    }

    @Test func agentSectionsListAgentItems() {
        let plan = AgentsLayoutPlan.sections(for: Self.build([Self.running("a"), Self.stopped("b")]))
        #expect(plan[0].items == [.agent(AgentRef(daemonID: Self.dionysus, name: "a"))])
    }

    @Test func restylingASectionReloadsItsStoppedRowToo() {
        let plan = AgentsLayoutPlan.sections(for: Self.build([Self.running("a"), Self.stopped("b")]))
        let reloads = AgentsLayoutPlan.sectionReloads(previous: plan, current: plan, restyled: [Self.sectionID])
        #expect(reloads == [Self.sectionID, Self.sectionID.stopped])
    }

    // MARK: reducer

    @MainActor
    @Test func tappingTheStoppedRowTogglesTheReveal() async {
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() }

        await store.send(.stoppedRowTapped(Self.sectionID)) { $0.revealedStopped = [Self.sectionID] }
        await store.send(.stoppedRowTapped(Self.sectionID)) { $0.revealedStopped = [] }
    }
}
