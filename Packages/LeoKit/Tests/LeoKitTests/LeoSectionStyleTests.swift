import Testing

@testable import LeoKit

struct LeoSectionStyleTests {
    @Test(arguments: ["rows", "compact", "tiles", "chips", "focus", "cards", ""])
    func rawValuesRoundTripIncludingUnknown(raw: String) {
        #expect(LeoSectionStyle(rawValue: raw).rawValue == raw)
    }

    @Test func knownRawValuesMapToTheirCases() {
        #expect(LeoSectionStyle(rawValue: "focus") == .focus)
        #expect(LeoSectionStyle(rawValue: "cards") == .unknown("cards"))
    }

    @Test func theMenuOffersTheFiveStylesInOrder() {
        #expect(LeoSectionStyle.selectable == [.rows, .compact, .tiles, .chips, .focus])
    }

    @Test func listStylesAreListsAndGridStylesAreGrids() {
        #expect([LeoSectionStyle.rows, .compact].allSatisfy { $0.layoutKind == .list })
        #expect([LeoSectionStyle.tiles, .chips, .focus].allSatisfy { $0.layoutKind == .grid })
    }

    @Test func eachStyleFallsBackToTheNearestDensity() {
        #expect(LeoSectionStyle.rows.fallbackDensity == .rows)
        #expect(LeoSectionStyle.compact.fallbackDensity == .rows)
        #expect(LeoSectionStyle.tiles.fallbackDensity == .tiles)
        #expect(LeoSectionStyle.chips.fallbackDensity == .tiles)
        #expect(LeoSectionStyle.focus.fallbackDensity == .tiles)
    }

    @Test func rowsAndTilesStoreNoStyleAndTheRestStoreTheirName() {
        #expect(LeoSectionStyle.rows.storedValue == "")
        #expect(LeoSectionStyle.tiles.storedValue == "")
        #expect(LeoSectionStyle.compact.storedValue == "compact")
        #expect(LeoSectionStyle.chips.storedValue == "chips")
        #expect(LeoSectionStyle.focus.storedValue == "focus")
    }

    @Test func onlyTheNewStylesNeedADaemonThatStoresStyle() {
        #expect([LeoSectionStyle.compact, .chips, .focus].allSatisfy { $0.needsDaemonSupport })
        #expect([LeoSectionStyle.rows, .tiles].allSatisfy { !$0.needsDaemonSupport })
    }
}
