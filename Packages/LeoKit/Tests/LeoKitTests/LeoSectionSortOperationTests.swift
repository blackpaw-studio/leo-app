import Foundation
import Testing

@testable import LeoKit

struct LeoSectionSortOperationTests {
    private static let idA = LeoSectionOperationTests.idA
    private static let idB = LeoSectionOperationTests.idB

    private static func layout(sortA: LeoSectionSort = .manual, sortB: LeoSectionSort = .manual) -> LeoSectionLayout {
        LeoSectionLayout(rev: 4, sections: [
            LeoAgentSection(id: idA, name: "A", density: .rows, sort: sortA, agents: ["a1", "a2", "a3", "needs"]),
            LeoAgentSection(id: idB, name: "B", density: .tiles, sort: sortB, agents: ["b1"]),
        ])
    }

    // MARK: setSort

    @Test func setSortChangesOnlyThatSectionsSort() throws {
        let next = try Self.layout().applying(.setSort(id: Self.idA, .name))

        #expect(next.sections[0].sort == .name)
        #expect(next.sections[1].sort == .manual)
        #expect(next.sections.map(\.agents) == Self.layout().sections.map(\.agents))
    }

    @Test func switchingBackToManualRestoresTheStoredOrder() throws {
        let sorted = try Self.layout().applying(.setSort(id: Self.idA, .name))
        let back = try sorted.applying(.setSort(id: Self.idA, .manual))

        #expect(back == Self.layout())
    }

    @Test func setSortOnAMissingSectionThrows() {
        #expect(throws: LeoSectionError.sectionMissing("nope")) {
            try Self.layout().applying(.setSort(id: "nope", .status))
        }
    }

    @Test func otherEditsKeepTheSort() throws {
        let sorted = Self.layout(sortA: .activity)
        #expect(try sorted.applying(.rename(id: Self.idA, name: "Renamed")).sections[0].sort == .activity)
        #expect(try sorted.applying(.setDensity(id: Self.idA, .tiles)).sections[0].sort == .activity)
        #expect(try sorted.applying(.moveSection(id: Self.idA, toIndex: 2)).sections[1].sort == .activity)
    }

    // MARK: reorderSorted

    @Test func aDropRewritesAgentsToTheOrderShownAndSwitchesToManual() throws {
        let shown = ["a3", "a1", "a2"]
        let next = try Self.layout(sortA: .name).applying(.reorderSorted(id: Self.idA, agent: "a2", toIndex: 0, shown: shown))

        #expect(next.sections[0].sort == .manual)
        #expect(Array(next.sections[0].agents.prefix(3)) == ["a2", "a3", "a1"])
    }

    @Test func aDropIndexIsAnOffsetBeforeTheMove() throws {
        let shown = ["a1", "a2", "a3"]
        let next = try Self.layout(sortA: .status).applying(.reorderSorted(id: Self.idA, agent: "a1", toIndex: 3, shown: shown))

        #expect(Array(next.sections[0].agents.prefix(3)) == ["a2", "a3", "a1"])
    }

    @Test func membersNotShownAreKeptAfterTheShownOnesInStoredOrder() throws {
        let next = try Self.layout(sortA: .name).applying(.reorderSorted(id: Self.idA, agent: "a3", toIndex: 0, shown: ["a1", "a2", "a3"]))

        #expect(next.sections[0].agents == ["a3", "a1", "a2", "needs"])
    }

    @Test func aDeletedMemberStillInTheStoredListIsNotDroppedEither() throws {
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: Self.idA, name: "A", density: .rows, sort: .name, agents: ["gone", "a1", "a2"]),
        ])
        let next = try layout.applying(.reorderSorted(id: Self.idA, agent: "a2", toIndex: 0, shown: ["a1", "a2"]))

        #expect(next.sections[0].agents == ["a2", "a1", "gone"])
    }

    @Test func aDropOnAMissingSectionThrows() {
        #expect(throws: LeoSectionError.sectionMissing("nope")) {
            try Self.layout().applying(.reorderSorted(id: "nope", agent: "a1", toIndex: 0, shown: ["a1"]))
        }
    }

    @Test func aDropFromAnotherSectionTakesTheAgentOutOfIt() throws {
        let next = try Self.layout(sortA: .name).applying(.reorderSorted(id: Self.idA, agent: "b1", toIndex: 1, shown: ["a1", "a2", "a3"]))

        #expect(next.sections[0].agents == ["a1", "b1", "a2", "a3", "needs"])
        #expect(next.sections[1].agents.isEmpty)
    }

    @Test func reorderingOneSectionLeavesOthersSortUntouched() throws {
        let next = try Self.layout(sortA: .name, sortB: .created).applying(.reorderSorted(id: Self.idA, agent: "a1", toIndex: 2, shown: ["a1", "a2", "a3"]))
        #expect(next.sections[1].sort == .created)
    }

    // MARK: moveAgent keeps a sorted target sorted

    @Test func movingAnAgentIntoASortedSectionKeepsTheSort() throws {
        let next = try Self.layout(sortA: .name, sortB: .status).applying(.moveAgent("a1", toSection: Self.idB, index: nil))

        #expect(next.sections[1].sort == .status)
        #expect(next.sections[1].agents == ["b1", "a1"])
        #expect(next.sections[0].sort == .name)
    }
}
