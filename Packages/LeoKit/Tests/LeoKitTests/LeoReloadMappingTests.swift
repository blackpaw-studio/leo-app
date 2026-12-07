import Testing
@testable import LeoKit

@Suite("LeoReloadMapping")
struct LeoReloadMappingTests {
    private func diff(_ old: [String], _ new: [String], cap: Int = LeoLineDiff.defaultMaxEditDistance) throws -> LeoReloadDiff {
        try LeoReloadDiff(from: old.joined(separator: "\n"), to: new.joined(separator: "\n"), maxEditDistance: cap)
    }

    @Test func caretBeforeChangedBlockExact() throws {
        let d = try diff(["a", "b", "c", "d"], ["a", "b", "X", "Y", "Z", "d"])
        #expect(LeoReloadMapping.mapPosition(0, through: d) == 0)
        #expect(LeoReloadMapping.mapPosition(1, through: d) == 1)
    }

    @Test func caretInsideMapsToBlockStart() throws {
        let d = try diff(["a", "b", "c", "d"], ["a", "X", "Y", "d"])
        #expect(LeoReloadMapping.mapPosition(1, through: d) == 1)
        #expect(LeoReloadMapping.mapPosition(2, through: d) == 1)
    }

    @Test func caretAfterShiftsByDelta() throws {
        let grown = try diff(["a", "b", "c"], ["a", "x", "y", "b", "c"])
        #expect(LeoReloadMapping.mapPosition(2, through: grown) == 4)
        let shrunk = try diff(["a", "b", "c", "d"], ["a", "d"])
        #expect(LeoReloadMapping.mapPosition(3, through: shrunk) == 1)
    }

    @Test func tooLargeClamps() throws {
        let old = (0..<50).map { "old \($0)" }
        let new = (0..<10).map { "new \($0)" }
        let d = try diff(old, new, cap: 2)
        #expect(LeoReloadMapping.mapPosition(40, through: d) == 9)
        #expect(LeoReloadMapping.mapPosition(3, through: d) == 3)
    }
}
