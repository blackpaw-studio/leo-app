import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A daemon's user sections in the sidebar: between Needs You and the
/// automatic groups, in stored order; Pinned stays local for a daemon with
/// no layout.
@MainActor struct LeoSidebarUserSectionsTests {
    private let prefs = LeoSidebarPreferences()

    private func makeSection(_ id: String, _ name: String, _ agents: [String]) -> LeoAgentSection {
        makeSection(id, name, .rows, agents)
    }

    private func makeSection(_ id: String, _ name: String, _ density: LeoSectionDensity, _ agents: [String]) -> LeoAgentSection {
        LeoAgentSection(id: id, name: name, density: density, agents: agents)
    }

    @Test func userSectionsSitBetweenNeedsYouAndAutoGroupsInStoredOrder() {
        let rows = [row("run"), row("asking", attention: .needsInput), row("off", status: .stopped), row("b"), row("a")]
        let layout = LeoSectionLayout(rev: 1, sections: [makeSection("s2", "Second", ["b"]), makeSection("s1", "First", .tiles, ["a", "off"])])
        let sections = LeoSidebarLayout.sections(rows: rows, query: "", preferences: prefs, host: .local, layout: layout)
        #expect(sections.map(\.title) == ["Needs You", "Second", "First", "Running"])
        #expect(sections.map(\.id) == [LeoSidebarLayout.needsYouSectionID, "section:s2", "section:s1", "running"])
        #expect(sections[1].rows.map(\.name) == ["b"])
        #expect(sections[2].rows.map(\.name) == ["a", "off"], "stored member order, not the sort order")
        #expect(sections[2].style == .tiles)
        #expect(sections[3].rows.map(\.name) == ["run"])
    }

    @Test func aSectionWithNoLiveMembersStillRendersItsHeader() {
        let layout = LeoSectionLayout(rev: 1, sections: [makeSection("s1", "Empty", ["ghost"])])
        let sections = LeoSidebarLayout.sections(rows: [row("a")], query: "", preferences: prefs, host: .local, layout: layout)
        #expect(sections.map(\.title) == ["Empty", "Running"])
        #expect(sections[0].rows.isEmpty)
    }

    @Test func aNeedsYouAgentLeavesItsSectionWhileAttentionIsUp() {
        let layout = LeoSectionLayout(rev: 1, sections: [makeSection("s1", "Mine", ["a", "b"])])
        let rows = [row("a", attention: .errored), row("b")]
        let sections = LeoSidebarLayout.sections(rows: rows, query: "", preferences: prefs, host: .local, layout: layout)
        #expect(sections.map(\.title) == ["Needs You", "Mine"])
        #expect(sections[1].rows.map(\.name) == ["b"])
        #expect(LeoSidebarLayout.sectionID(of: rows[0], preferences: prefs, layout: layout) == LeoSidebarLayout.needsYouSectionID)
        #expect(LeoSidebarLayout.sectionID(of: rows[1], preferences: prefs, layout: layout) == "section:s1")
    }

    @Test func nilLayoutKeepsLocalPinnedSection() {
        let prefs = LeoSidebarPreferences(pinned: [LeoAgentRow.ID(host: .local, name: "a")])
        let sections = LeoSidebarLayout.sections(rows: [row("a"), row("b")], query: "", preferences: prefs, host: .local, layout: nil)
        #expect(sections.map(\.title) == ["Pinned", "Running"])
    }

    @Test func aDaemonLayoutIgnoresLocalPins() {
        let prefs = LeoSidebarPreferences(pinned: [LeoAgentRow.ID(host: .local, name: "a")])
        let sections = LeoSidebarLayout.sections(rows: [row("a")], query: "", preferences: prefs, host: .local, layout: .empty)
        #expect(sections.map(\.title) == ["Running"])
    }

    @Test func withAFilterTheResultIsStillOneFlatList() {
        let layout = LeoSectionLayout(rev: 1, sections: [makeSection("s1", "Mine", ["alpha"])])
        let sections = LeoSidebarLayout.sections(rows: [row("alpha"), row("alps")], query: "al", preferences: prefs, host: .local, layout: layout)
        #expect(sections.map(\.title) == ["Running"])
        #expect(Set(sections.flatMap(\.rows).map(\.name)) == ["alpha", "alps"])
    }

    @Test func collapsedStateIsKeyedBySectionID() {
        let layout = LeoSectionLayout(rev: 1, sections: [makeSection("s1", "Mine", ["a"])])
        let collapsed = LeoSidebarPreferences(collapsed: [.local: ["section:s1"]])
        let sections = LeoSidebarLayout.sections(rows: [row("a")], query: "", preferences: collapsed, host: .local, layout: layout)
        #expect(sections[0].isCollapsed)
        #expect(LeoSidebarLayout.visibleRows(rows: [row("a")], query: "", preferences: collapsed, host: .local, layout: layout).isEmpty)
        #expect(LeoSidebarLayout.orderedRows([row("a")], preferences: collapsed, host: .local, layout: layout).map(\.name) == ["a"])
    }

    private func row(_ name: String, status: LeoAgentStatus = .running, attention: LeoAttentionBadge? = nil) -> LeoAgentRow {
        LeoAgentRow(host: .local, name: name, template: nil, status: status, activity: .idle, actionDetail: nil, attention: attention)
    }
}
