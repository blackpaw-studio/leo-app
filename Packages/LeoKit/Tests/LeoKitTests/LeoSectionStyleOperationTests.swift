import Testing

@testable import LeoKit

struct LeoSectionStyleOperationTests {
    private static let idA = "5C1E0000-0000-4000-8000-00000000000A"
    private static let idB = "5C1E0000-0000-4000-8000-00000000000B"
    private static let idC = "5C1E0000-0000-4000-8000-00000000000C"

    private static func layout(styleRaw: String?, sort: LeoSectionSort = .manual) -> LeoSectionLayout {
        LeoSectionLayout(rev: 4, sections: [
            LeoAgentSection(id: idA, name: "A", density: .rows, styleRaw: styleRaw, sort: sort, agents: ["a1", "a2", "a3"]),
            LeoAgentSection(id: idB, name: "B", density: .tiles, styleRaw: styleRaw, agents: ["b1"]),
        ])
    }

    // MARK: setStyle

    @Test(arguments: [
        (LeoSectionStyle.compact, LeoSectionDensity.rows, "compact"),
        (.chips, .tiles, "chips"),
        (.focus, .tiles, "focus"),
        (.rows, .rows, ""),
        (.tiles, .tiles, ""),
    ])
    func setStyleWritesBothFields(style: LeoSectionStyle, density: LeoSectionDensity, stored: String) throws {
        let changed = try Self.layout(styleRaw: "").applying(.setStyle(id: Self.idA, style))
        #expect(changed.sections[0].density == density)
        #expect(changed.sections[0].styleRaw == stored)
        #expect(changed.sections[0].style == style)
    }

    @Test func setStyleLeavesOtherSectionsAlone() throws {
        let before = Self.layout(styleRaw: "")
        let changed = try before.applying(.setStyle(id: Self.idA, .focus))
        #expect(changed.sections[1] == before.sections[1])
    }

    @Test(arguments: [LeoSectionStyle.compact, .chips, .focus])
    func aNewStyleOnADaemonWithoutStyleThrows(style: LeoSectionStyle) {
        #expect(throws: LeoSectionError.styleUnsupported) {
            try Self.layout(styleRaw: nil).applying(.setStyle(id: Self.idA, style))
        }
    }

    @Test func rowsAndTilesOnADaemonWithoutStyleChangeOnlyTheDensity() throws {
        let changed = try Self.layout(styleRaw: nil).applying(.setStyle(id: Self.idA, .tiles))
        #expect(changed.sections[0].density == .tiles)
        #expect(changed.sections[0].styleRaw == nil)
        #expect(!changed.sections[0].supportsStyle)
    }

    @Test func setStyleKeepsAnUnknownDensityRawOnOtherSections() throws {
        let future = LeoAgentSection(id: Self.idC, name: "C", densityRaw: "grid", styleRaw: "cards", sort: .manual, agents: [])
        let layout = LeoSectionLayout(rev: 1, sections: Self.layout(styleRaw: "").sections + [future])
        let changed = try layout.applying(.setStyle(id: Self.idA, .chips))
        #expect(changed.sections[2] == future)
    }

    @Test func otherEditsKeepStyleAndUnknownDensity() throws {
        let future = LeoAgentSection(id: Self.idC, name: "C", densityRaw: "grid", styleRaw: "cards", sort: .manual, agents: ["x"])
        let layout = LeoSectionLayout(rev: 1, sections: [future])
        let edited = try layout.applying(.rename(id: Self.idC, name: "D")).applying(.setSort(id: Self.idC, .name))
        #expect(edited.sections[0].densityRaw == "grid")
        #expect(edited.sections[0].styleRaw == "cards")
    }

    // MARK: create

    @Test func aNewSectionInheritsStyleSupportFromItsSiblings() throws {
        let created = try Self.layout(styleRaw: "").applying(.create(id: Self.idC, name: "C", density: .rows, agents: [], index: nil))
        #expect(created.sections[2].styleRaw == "")
        #expect(created.sections[2].supportsStyle)
    }

    @Test func aNewSectionOnADaemonWithoutStyleSendsNone() throws {
        let created = try Self.layout(styleRaw: nil).applying(.create(id: Self.idC, name: "C", density: .rows, agents: [], index: nil))
        #expect(created.sections[2].styleRaw == nil)
    }

    @Test func aFirstSectionHasNoStyleToInherit() throws {
        let created = try LeoSectionLayout.empty.applying(.create(id: Self.idC, name: "C", density: .rows, agents: [], index: nil))
        #expect(created.sections[0].styleRaw == nil)
    }

    // MARK: makeFocus

    @Test func makeFocusMovesTheAgentFirstAndKeepsTheSort() throws {
        let changed = try Self.layout(styleRaw: "focus", sort: .activity).applying(.makeFocus(id: Self.idA, agent: "a3"))
        #expect(changed.sections[0].agents == ["a3", "a1", "a2"])
        #expect(changed.sections[0].sort == .activity)
    }

    @Test func makeFocusTakesAnAgentFromAnotherSection() throws {
        let changed = try Self.layout(styleRaw: "focus").applying(.makeFocus(id: Self.idA, agent: "b1"))
        #expect(changed.sections[0].agents == ["b1", "a1", "a2", "a3"])
        #expect(changed.sections[1].agents == [])
    }

    @Test func makeFocusOnTheFirstAgentChangesNothing() throws {
        let layout = Self.layout(styleRaw: "focus")
        #expect(try layout.applying(.makeFocus(id: Self.idA, agent: "a1")) == layout)
    }

    @Test func makeFocusInAMissingSectionThrows() {
        #expect(throws: LeoSectionError.sectionMissing("gone")) {
            try Self.layout(styleRaw: "focus").applying(.makeFocus(id: "gone", agent: "a1"))
        }
    }
}
