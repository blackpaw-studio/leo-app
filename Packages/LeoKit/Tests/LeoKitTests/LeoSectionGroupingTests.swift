import Foundation
import Testing

@testable import LeoKit

struct LeoSectionGroupingTests {
    private static let idA = LeoSectionOperationTests.idA
    private static let idB = LeoSectionOperationTests.idB

    private static let layout = LeoSectionLayout(rev: 3, sections: [
        LeoAgentSection(id: idA, name: "A", density: .tiles, agents: ["c", "a", "gone"]),
        LeoAgentSection(id: idB, name: "B", density: .rows, agents: ["d"]),
    ])

    @Test func sectionsKeepStoredOrderAndStoredMemberOrder() {
        let groups = LeoSectionGrouping.groups(agentNames: ["a", "b", "c", "d"], layout: Self.layout, excluded: [])

        #expect(groups.sections.map(\.section.id) == [Self.idA, Self.idB])
        #expect(groups.sections.map(\.members) == [["c", "a"], ["d"]])
    }

    @Test func staleNamesOfDeletedAgentsAreIgnored() {
        let groups = LeoSectionGrouping.groups(agentNames: ["a", "c", "d"], layout: Self.layout, excluded: [])
        #expect(groups.sections[0].members == ["c", "a"])
        #expect(!groups.sections.flatMap(\.members).contains("gone"))
    }

    @Test func needsYouAgentLeavesItsSectionWhileAttentionIsUp() {
        let groups = LeoSectionGrouping.groups(agentNames: ["a", "b", "c", "d"], layout: Self.layout, excluded: ["a"])

        #expect(groups.sections[0].members == ["c"])
        #expect(!groups.ungrouped.contains("a"))
    }

    @Test func ungroupedKeepsInputOrderAndExcludesSectionedAndNeedsYouAgents() {
        let groups = LeoSectionGrouping.groups(agentNames: ["z", "a", "y", "b", "x"], layout: Self.layout, excluded: ["x"])
        #expect(groups.ungrouped == ["z", "y", "b"])
    }

    @Test func aSectionWithNoLiveMembersIsStillListed() {
        let groups = LeoSectionGrouping.groups(agentNames: ["b"], layout: Self.layout, excluded: [])
        #expect(groups.sections.map(\.members) == [[], []])
    }

    @Test func noLayoutMeansEverythingIsUngrouped() {
        let groups = LeoSectionGrouping.groups(agentNames: ["a", "b"], layout: .empty, excluded: [])
        #expect(groups.sections.isEmpty && groups.ungrouped == ["a", "b"])
    }
}
