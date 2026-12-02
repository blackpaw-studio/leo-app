import Foundation
import Testing

@testable import LeoKit

struct LeoSectionOperationTests {
    static let idA = "5C1E0000-0000-4000-8000-00000000000A"
    static let idB = "5C1E0000-0000-4000-8000-00000000000B"
    static let idC = "5C1E0000-0000-4000-8000-00000000000C"

    static func section(_ id: String, _ name: String = "S", _ density: LeoSectionDensity = .rows, _ agents: [String] = []) -> LeoAgentSection {
        LeoAgentSection(id: id, name: name, density: density, agents: agents)
    }

    static let base = LeoSectionLayout(rev: 4, sections: [
        section(idA, "A", .rows, ["a1", "a2", "a3"]),
        section(idB, "B", .tiles, ["b1"]),
    ])

    // MARK: moveAgent

    @Test func moveAgentBetweenSectionsKeepsAtMostOneMembership() throws {
        let moved = try Self.base.applying(.moveAgent("a2", toSection: Self.idB, index: nil))

        #expect(moved.sections[0].agents == ["a1", "a3"])
        #expect(moved.sections[1].agents == ["b1", "a2"])
        #expect(moved.sections.flatMap(\.agents).filter { $0 == "a2" }.count == 1)
    }

    @Test func moveAgentIntoAnotherSectionHonoursTheIndex() throws {
        let moved = try Self.base.applying(.moveAgent("a2", toSection: Self.idB, index: 0))
        #expect(moved.sections[1].agents == ["a2", "b1"])
    }

    @Test(arguments: [-5, 99])
    func moveAgentClampsTheIndex(index: Int) throws {
        let moved = try Self.base.applying(.moveAgent("a1", toSection: Self.idB, index: index))
        #expect(moved.sections[1].agents == (index < 0 ? ["a1", "b1"] : ["b1", "a1"]))
    }

    /// `index` is an offset in the list before the move (SwiftUI `onMove` /
    /// `NSTableView` drop row), so a downward move lands where it was dropped.
    @Test(arguments: [
        ("a1", 2, ["a2", "a1", "a3"]),  // dropped between a2 and a3
        ("a1", 3, ["a2", "a3", "a1"]),  // dropped after the last row
        ("a1", 0, ["a1", "a2", "a3"]),  // dropped on its own top edge
        ("a1", 1, ["a1", "a2", "a3"]),  // dropped on its own bottom edge
        ("a3", 0, ["a3", "a1", "a2"]),  // upward move to the top
        ("a3", 1, ["a1", "a3", "a2"]),  // upward move between a1 and a2
        ("a2", 3, ["a1", "a3", "a2"]),  // downward move to the end
    ])
    func moveAgentWithinItsSectionLandsWhereItWasDropped(agent: String, index: Int, expected: [String]) throws {
        let moved = try Self.base.applying(.moveAgent(agent, toSection: Self.idA, index: index))
        #expect(moved.sections[0].agents == expected)
        #expect(moved.sections[1] == Self.base.sections[1])
    }

    @Test func moveAgentAdoptsAnAgentInNoSection() throws {
        let moved = try Self.base.applying(.moveAgent("loose", toSection: Self.idA, index: 1))
        #expect(moved.sections[0].agents == ["a1", "loose", "a2", "a3"])
    }

    // MARK: removeAgent

    @Test func removeAgentTakesItOutOfItsSection() throws {
        let removed = try Self.base.applying(.removeAgent("a2"))
        #expect(removed.sections[0].agents == ["a1", "a3"])
    }

    @Test func removeAgentInNoSectionChangesNothing() throws {
        #expect(try Self.base.applying(.removeAgent("loose")) == Self.base)
    }

    // MARK: create

    @Test func createInsertsAtTheIndexAndTakesAgentsFromTheirSections() throws {
        let created = try Self.base.applying(
            .create(id: Self.idC, name: "  New  ", density: .tiles, agents: ["a3", "b1", "loose"], index: 1)
        )

        #expect(created.sections.map(\.id) == [Self.idA, Self.idC, Self.idB])
        #expect(created.sections[1].name == "New")
        #expect(created.sections[1].density == .tiles)
        #expect(created.sections[1].agents == ["a3", "b1", "loose"])
        #expect(created.sections[0].agents == ["a1", "a2"])
        #expect(created.sections[2].agents == [])
    }

    @Test func createWithoutAnIndexAppends() throws {
        let created = try Self.base.applying(.create(id: Self.idC, name: "C", density: .rows, agents: [], index: nil))
        #expect(created.sections.map(\.id) == [Self.idA, Self.idB, Self.idC])
    }

    @Test func createIgnoresRepeatedAgentNames() throws {
        let created = try Self.base.applying(.create(id: Self.idC, name: "C", density: .rows, agents: ["x", "x"], index: nil))
        #expect(created.sections[2].agents == ["x"])
    }

    // MARK: rename, density, reorder, delete

    @Test func renameTrimsTheName() throws {
        let renamed = try Self.base.applying(.rename(id: Self.idB, name: " Later "))
        #expect(renamed.sections[1].name == "Later")
        #expect(renamed.sections[1].agents == ["b1"])
    }

    @Test func setDensitySwitchesOnlyThatSection() throws {
        let changed = try Self.base.applying(.setDensity(id: Self.idA, .tiles))
        #expect(changed.sections.map(\.density) == [.tiles, .tiles])
    }

    @Test(arguments: [2, 9])
    func moveSectionToOrPastTheEndPutsItLast(index: Int) throws {
        let moved = try Self.base.applying(.moveSection(id: Self.idA, toIndex: index))
        #expect(moved.sections.map(\.id) == [Self.idB, Self.idA])
    }

    @Test func moveSectionDroppedOnItsOwnEdgeChangesNothing() throws {
        #expect(try Self.base.applying(.moveSection(id: Self.idA, toIndex: 1)).sections == Self.base.sections)
        #expect(try Self.base.applying(.moveSection(id: Self.idA, toIndex: 0)).sections == Self.base.sections)
    }

    @Test func moveSectionDownwardLandsWhereItWasDropped() throws {
        let three = LeoSectionLayout(rev: 1, sections: Self.base.sections + [Self.section(Self.idC, "C")])
        let moved = try three.applying(.moveSection(id: Self.idA, toIndex: 2))  // between B and C
        #expect(moved.sections.map(\.id) == [Self.idB, Self.idA, Self.idC])
    }

    @Test func moveSectionBeforeTheStartPutsItFirst() throws {
        let moved = try Self.base.applying(.moveSection(id: Self.idB, toIndex: -4))
        #expect(moved.sections.map(\.id) == [Self.idB, Self.idA])
    }

    @Test func deleteDropsTheSectionAndItsMembersFallToNoSection() throws {
        let deleted = try Self.base.applying(.delete(id: Self.idA))
        #expect(deleted.sections.map(\.id) == [Self.idB])
        #expect(deleted.section(containing: "a1") == nil)
    }

    @Test func applyingLeavesTheRevisionForTheServerToBump() throws {
        #expect(try Self.base.applying(.rename(id: Self.idA, name: "Z")).rev == 4)
    }

    // MARK: missing section

    @Test(arguments: [
        LeoSectionOperation.moveAgent("a1", toSection: "gone", index: nil),
        .rename(id: "gone", name: "X"),
        .setDensity(id: "gone", .tiles),
        .moveSection(id: "gone", toIndex: 0),
        .delete(id: "gone"),
    ])
    func anOperationNamingAMissingSectionThrows(op: LeoSectionOperation) {
        #expect(throws: LeoSectionError.sectionMissing("gone")) { try Self.base.applying(op) }
    }

    @Test func aFailedMoveLeavesAgentsWhereTheyWere() {
        #expect(throws: LeoSectionError.sectionMissing("gone")) {
            try Self.base.applying(.moveAgent("a1", toSection: "gone", index: nil))
        }
    }

    // MARK: validation limits

    @Test func validLayoutPasses() throws {
        try Self.base.validated()
        try LeoSectionLayout.empty.validated()
    }

    @Test(arguments: [
        ([Self.section("", "A")], LeoSectionError.invalidID("")),
        ([Self.section("not-a-uuid", "A")], LeoSectionError.invalidID("not-a-uuid")),
        ([Self.section(idA, "A"), Self.section(idA, "B")], LeoSectionError.duplicateID(idA)),
        ([Self.section(idA, "   ")], LeoSectionError.invalidName),
        ([Self.section(idA, String(repeating: "x", count: 41))], LeoSectionError.invalidName),
        ([Self.section(idA, "A", .rows, [""])], LeoSectionError.emptyAgentName),
        ([Self.section(idA, "A", .rows, ["x"]), Self.section(idB, "B", .rows, ["x"])], LeoSectionError.duplicateAgent("x")),
        ([Self.section(idA, "A", .rows, ["x", "x"])], LeoSectionError.duplicateAgent("x")),
    ])
    func validationRejectsWhatTheDaemonRejects(sections: [LeoAgentSection], expected: LeoSectionError) {
        #expect(throws: expected) { try LeoSectionLayout(rev: 0, sections: sections).validated() }
    }

    /// The daemon counts runes (unicode scalars), not grapheme clusters: a
    /// family emoji is five of them.
    @Test func nameLengthCountsUnicodeScalarsLikeTheDaemon() throws {
        let family = "👨‍👩‍👧"
        #expect(family.count == 1 && family.unicodeScalars.count == 5)
        try LeoSectionLayout(rev: 0, sections: [Self.section(Self.idA, String(repeating: family, count: 8))]).validated()
        #expect(throws: LeoSectionError.invalidName) {
            try LeoSectionLayout(rev: 0, sections: [Self.section(Self.idA, String(repeating: family, count: 9))]).validated()
        }
    }

    @Test func aNameOfExactlyFortyCharactersIsValid() throws {
        try LeoSectionLayout(rev: 0, sections: [Self.section(Self.idA, String(repeating: "x", count: 40))]).validated()
    }

    @Test func moreThanTwentySectionsIsRejected() throws {
        let sections = (0...20).map { Self.section(UUID().uuidString, "S\($0)") }
        #expect(throws: LeoSectionError.tooManySections) { try LeoSectionLayout(rev: 0, sections: sections).validated() }
        try LeoSectionLayout(rev: 0, sections: Array(sections.dropLast())).validated()
    }

    @Test func moreThanTwoHundredAgentsIsRejected() throws {
        let names = (0...200).map { "agent-\($0)" }
        let over = LeoSectionLayout(rev: 0, sections: [Self.section(Self.idA, "A", .rows, names)])
        #expect(throws: LeoSectionError.tooManyAgents) { try over.validated() }
        try LeoSectionLayout(rev: 0, sections: [Self.section(Self.idA, "A", .rows, Array(names.dropLast()))]).validated()
    }

    @Test func applyingRejectsAnOperationThatBreaksALimit() {
        let full = LeoSectionLayout(rev: 1, sections: (0..<20).map { Self.section(UUID().uuidString, "S\($0)") })
        #expect(throws: LeoSectionError.tooManySections) {
            try full.applying(.create(id: UUID().uuidString, name: "One more", density: .rows, agents: [], index: nil))
        }
        #expect(throws: LeoSectionError.invalidName) { try Self.base.applying(.rename(id: Self.idA, name: "  ")) }
    }
}
