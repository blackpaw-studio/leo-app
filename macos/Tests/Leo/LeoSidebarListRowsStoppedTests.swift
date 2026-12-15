import Testing

@testable import Ghostty
@testable import LeoKit

/// The "N stopped" row counts as a table row of its section, so the
/// off-screen attention indicator stays in step with the list.
struct LeoSidebarListRowsStoppedTests {
    typealias Group = LeoSidebarListRows.Group
    typealias Machine = LeoSidebarListRows.Machine

    private func agents(_ names: [String]) -> [Group.Agent] { names.map { .init(id: LeoAgentID(host: .local, name: $0), dispatchRows: 0) } }

    private func indices(_ machine: Machine) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: LeoSidebarListRows.rows(of: [machine]).agentRows.map { ($0.id.name, $0.tableRow) })
    }

    @Test func aListSectionsStoppedRowPushesTheNextGroupDown() {
        let first = Group(isCollapsed: false, agents: agents(["a"]), trailingRows: 1)
        let machine = Machine(content: .groups, groups: [first, Group(isCollapsed: false, agents: agents(["b"]))])
        // 0 header, 1 title, 2 a, 3 stopped row, 4 title, 5 b
        #expect(indices(machine) == ["a": 2, "b": 5])
        #expect(LeoSidebarListRows.rows(of: [machine]).rowCount == 6)
    }

    @Test func aGridSectionsStoppedRowFollowsTheGridRow() {
        let grid = Group(isCollapsed: false, agents: agents(["a", "b"]), isTiles: true, trailingRows: 1)
        let machine = Machine(content: .groups, groups: [grid, Group(isCollapsed: false, agents: agents(["c"]))])
        // 0 header, 1 title, 2 grid, 3 stopped row, 4 title, 5 c
        #expect(indices(machine) == ["a": 2, "b": 2, "c": 5])
    }

    @Test func anAllHiddenGridHasNoGridRowButKeepsTheStoppedRow() {
        let grid = Group(isCollapsed: false, agents: [], isTiles: true, trailingRows: 1)
        let machine = Machine(content: .groups, groups: [grid, Group(isCollapsed: false, agents: agents(["z"]))])
        // 0 header, 1 title, 2 stopped row, 3 title, 4 z
        #expect(indices(machine) == ["z": 4])
    }

    @Test func aCollapsedSectionListsNoStoppedRow() {
        let collapsed = Group(isCollapsed: true, agents: agents(["a"]), trailingRows: 1)
        let machine = Machine(content: .groups, groups: [collapsed, Group(isCollapsed: false, agents: agents(["b"]))])
        // 0 header, 1 title, 2 title, 3 b
        #expect(indices(machine) == ["b": 3])
    }
}
