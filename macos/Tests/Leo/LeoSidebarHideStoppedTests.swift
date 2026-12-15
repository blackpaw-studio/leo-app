import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Per-section Hide Stopped in the sidebar: what a section shows, what the
/// "N stopped" row says, and how a reveal ends.
@MainActor struct LeoSidebarHideStoppedTests {
    private static let s1 = "11111111-1111-1111-1111-111111111111"
    private static let s2 = "22222222-2222-2222-2222-222222222222"
    private let prefs = LeoSidebarPreferences()

    private func row(_ name: String, status: LeoAgentStatus = .running, attention: LeoAttentionBadge? = nil, movedTo: String? = nil) -> LeoAgentRow {
        LeoAgentRow(
            host: .local, name: name, template: nil, status: status, activity: .idle, actionDetail: nil,
            attention: attention, movedTo: movedTo
        )
    }

    private func stopped(_ name: String) -> LeoAgentRow { row(name, status: .stopped) }

    private func section(
        _ id: String, hide: Bool?, _ agents: [String], style: String? = nil, sort: LeoSectionSort = .manual
    ) -> LeoAgentSection {
        LeoAgentSection(id: id, name: "S\(id.prefix(1))", density: .rows, styleRaw: style, sort: sort, hideStopped: hide, agents: agents)
    }

    private func sections(
        _ rows: [LeoAgentRow], _ layout: [LeoAgentSection], query: String = "", stopped: LeoStoppedVisibility = .none
    ) -> [LeoSidebarSection] {
        LeoSidebarLayout.sections(
            rows: rows, query: query, preferences: prefs, host: .local, layout: LeoSectionLayout(rev: 1, sections: layout), stopped: stopped
        )
    }

    private func key(_ id: String) -> LeoSectionKey { LeoSectionKey(host: .local, sectionID: LeoSidebarLayout.userSectionID(id)) }

    // MARK: layout

    @Test func onlySectionsWithTheFlagAreFiltered() {
        let rows = [row("a"), stopped("b"), row("c"), stopped("d")]
        let result = sections(rows, [section(Self.s1, hide: true, ["a", "b"]), section(Self.s2, hide: false, ["c", "d"])])
        #expect(result[0].rows.map(\.name) == ["a"])
        #expect(result[0].stoppedRow == LeoStoppedRow(count: 1, isRevealed: false))
        #expect(result[1].rows.map(\.name) == ["c", "d"])
        #expect(result[1].stoppedRow == nil)
    }

    @Test func aSectionFromADaemonWithoutTheFieldIsUnfiltered() {
        let result = sections([row("a"), stopped("b")], [section(Self.s1, hide: nil, ["a", "b"])])
        #expect(result[0].rows.map(\.name) == ["a", "b"])
        #expect(result[0].stoppedRow == nil)
    }

    @Test func aMovedAgentIsHidden() {
        let result = sections([row("a"), row("b", status: .stopped, movedTo: "nas")], [section(Self.s1, hide: true, ["a", "b"])])
        #expect(result[0].rows.map(\.name) == ["a"])
        #expect(result[0].stoppedRow?.count == 1)
    }

    @Test func aStoppedAgentThatNeedsYouLeavesForNeedsYouNotForTheStoppedRow() {
        let rows = [row("a"), row("b", status: .stopped, attention: .needsInput)]
        let result = sections(rows, [section(Self.s1, hide: true, ["a", "b"])])
        #expect(result.map(\.title) == ["Needs You", "S1"])
        #expect(result[1].stoppedRow == nil)
    }

    @Test func aSectionOfOnlyStoppedAgentsKeepsItsHeaderAndRow() {
        let result = sections([stopped("a"), stopped("b")], [section(Self.s1, hide: true, ["a", "b"])])
        #expect(result.map(\.title) == ["S1"])
        #expect(result[0].rows.isEmpty)
        #expect(result[0].stoppedRow?.count == 2)
    }

    @Test func searchBypassesTheFilter() {
        let rows = [row("alpha"), stopped("alps")]
        let result = sections(rows, [section(Self.s1, hide: true, ["alpha", "alps"])], query: "al")
        #expect(Set(result.flatMap(\.rows).map(\.name)) == ["alpha", "alps"])
        #expect(result.allSatisfy { $0.stoppedRow == nil })
    }

    @Test func theSelectedStoppedAgentStaysShownAndIsNotCounted() {
        let rows = [row("a"), stopped("b"), stopped("c")]
        let visibility = LeoStoppedVisibility(selected: LeoAgentRow.ID(host: .local, name: "b"))
        let result = sections(rows, [section(Self.s1, hide: true, ["a", "b", "c"])], stopped: visibility)
        #expect(result[0].rows.map(\.name) == ["a", "b"])
        #expect(result[0].stoppedRow?.count == 1)
    }

    @Test func aRevealShowsThemAndTheRowOffersToHideThem() {
        let visibility = LeoStoppedVisibility(selected: nil, revealed: [key(Self.s1)])
        let result = sections([row("a"), stopped("b")], [section(Self.s1, hide: true, ["a", "b"])], stopped: visibility)
        #expect(result[0].rows.map(\.name) == ["a", "b"])
        #expect(result[0].stoppedRow == LeoStoppedRow(count: 1, isRevealed: true))
    }

    @Test func aRevealIsPerMachine() {
        let visibility = LeoStoppedVisibility(selected: nil, revealed: [LeoSectionKey(host: .remote("box"), sectionID: "section:\(Self.s1)")])
        let result = sections([row("a"), stopped("b")], [section(Self.s1, hide: true, ["a", "b"])], stopped: visibility)
        #expect(result[0].rows.map(\.name) == ["a"])
    }

    @Test func focusPicksItsCardFromTheShownAgents() {
        let result = sections(
            [stopped("boss"), row("x"), row("y")], [section(Self.s1, hide: true, ["boss", "x", "y"], style: "focus")]
        )
        #expect(result[0].focusRow?.name == "x")
        #expect(result[0].helperRows.map(\.name) == ["y"])
    }

    @Test func hiddenAgentsStayInTheStoredOrderOfASortedSection() {
        let result = sections(
            [row("b"), stopped("m"), row("a")], [section(Self.s1, hide: true, ["b", "m", "a"], sort: .name)]
        )
        #expect(result[0].rows.map(\.name) == ["a", "b"])
    }

    // MARK: model

    private func makeModel(_ rows: [LeoAgentRow], layout: [LeoAgentSection]) -> LeoSidebarModel {
        let model = LeoSidebarModel(snapshot: LeoSidebarSnapshot(rows: rows, connectivity: .connected, generation: 1))
        model.layouts[.local] = LeoSectionLayout(rev: 1, sections: layout)
        return model
    }

    private func id(_ name: String) -> LeoAgentRow.ID { LeoAgentRow.ID(host: .local, name: name) }

    private static let twoSections = [
        LeoAgentSection(id: s1, name: "One", density: .rows, hideStopped: true, agents: ["a", "b"]),
        LeoAgentSection(id: s2, name: "Two", density: .rows, hideStopped: true, agents: ["c", "d"]),
    ]

    private static let rows = ["a", "c"].map { LeoAgentRow(host: .local, name: $0, template: nil, status: .running, activity: .idle, actionDetail: nil) }
        + ["b", "d"].map { LeoAgentRow(host: .local, name: $0, template: nil, status: .stopped, activity: .idle, actionDetail: nil) }

    @Test func machineSectionsVisibleRowsOrderedRowsAndNavigationAgree() {
        let model = makeModel(Self.rows, layout: Self.twoSections)
        let shown = ["a", "c"]
        #expect(model.machineSections.flatMap(\.sections).flatMap(\.rows).map(\.name) == shown)
        #expect(model.visibleRows.map(\.name) == shown)
        #expect(model.orderedRows.map(\.name) == shown)
        #expect(model.navigableItems(terminalIDs: []) == shown.map { .agent(id($0)) })

        model.toggleStoppedRevealed(key(Self.s1))
        let revealed = ["a", "b", "c"]
        #expect(model.machineSections.flatMap(\.sections).flatMap(\.rows).map(\.name) == revealed)
        #expect(model.visibleRows.map(\.name) == revealed)
        #expect(model.orderedRows.map(\.name) == revealed)
        #expect(model.navigableItems(terminalIDs: []) == revealed.map { .agent(id($0)) })
    }

    @Test func aRevealSurvivesSelectingInsideItsSectionAndEndsOutside() {
        let model = makeModel(Self.rows, layout: Self.twoSections)
        model.toggleStoppedRevealed(key(Self.s1))

        model.selection = id("b")
        #expect(model.revealedStopped == [key(Self.s1)])
        model.selection = id("a")
        #expect(model.revealedStopped == [key(Self.s1)])
        model.selection = id("c")
        #expect(model.revealedStopped.isEmpty)
    }

    @Test func clearingTheSelectionLeavesRevealsAlone() {
        let model = makeModel(Self.rows, layout: Self.twoSections)
        model.selection = id("a")
        model.toggleStoppedRevealed(key(Self.s1))
        model.selection = nil
        #expect(model.revealedStopped == [key(Self.s1)])
    }

    @Test func tappingTheRowTwiceHidesThemAgain() {
        let model = makeModel(Self.rows, layout: Self.twoSections)
        model.toggleStoppedRevealed(key(Self.s1))
        model.toggleStoppedRevealed(key(Self.s1))
        #expect(model.revealedStopped.isEmpty)
    }

    @Test func turningTheFlagOnStartsTheSectionClosed() {
        let model = makeModel(Self.rows, layout: Self.twoSections)
        model.toggleStoppedRevealed(key(Self.s1))
        model.setHideStopped(true, sectionID: Self.s1, host: .local)
        #expect(model.revealedStopped.isEmpty)
    }

    // MARK: drops keep hidden members

    @Test func aManualDropAmongVisibleAgentsLeavesHiddenOnesInTheirStoredPlace() throws {
        let layout = LeoSectionLayout(rev: 1, sections: [section(Self.s1, hide: true, ["a", "gone", "b", "c"])])
        // The row for "b" sits at its stored offset (2), as `LeoSectionMemberModifier` reports it.
        let op = try #require(LeoSectionDrop.operation(
            dragged: .agent(id("c")), target: .member(host: .local, sectionID: Self.s1, index: 2), layout: layout
        ))
        let result = try layout.applying(op)
        #expect(result.sections[0].agents == ["a", "gone", "c", "b"])
    }

    @Test func aSortedDropKeepsHiddenMembersAfterTheReorderedOnes() throws {
        let layout = LeoSectionLayout(rev: 1, sections: [section(Self.s1, hide: true, ["gone", "x", "y"], sort: .name)])
        let op = try #require(LeoSectionDrop.operation(
            dragged: .agent(id("y")), target: .member(host: .local, sectionID: Self.s1, index: 0), layout: layout, shown: { _ in ["x", "y"] }
        ))
        let result = try layout.applying(op)
        #expect(result.sections[0].agents == ["y", "x", "gone"])
        #expect(result.sections[0].sort == .manual)
        #expect(result.sections[0].hidesStopped)
    }
}
