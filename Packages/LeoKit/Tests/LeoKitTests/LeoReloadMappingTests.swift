import Testing
import LeoKit

@Suite("LeoReloadMapping")
struct LeoReloadMappingTests {
    private func diff(_ old: [String], _ new: [String], cap: Int = LeoLineDiff.defaultMaxEditDistance) throws -> LeoReloadDiff {
        try LeoReloadDiff(from: old.joined(separator: "\n"), to: new.joined(separator: "\n"), maxEditDistance: cap)
    }

    private func map(_ line: Int, _ d: LeoReloadDiff) -> Int { LeoReloadMapping.mapPosition(line, through: d) }

    @Test func caretBeforeChangedBlockExact() throws {
        let d = try diff(["a", "b", "c", "d"], ["a", "b", "X", "Y", "Z", "d"])
        #expect(map(0, d) == 0)
        #expect(map(1, d) == 1)
    }

    @Test func caretInsideMapsToBlockStart() throws {
        let d = try diff(["a", "b", "c", "d"], ["a", "X", "Y", "d"])
        #expect(map(1, d) == 1)
        #expect(map(2, d) == 1)
    }

    @Test func caretAfterShiftsByDelta() throws {
        let grown = try diff(["a", "b", "c"], ["a", "x", "y", "b", "c"])
        #expect(map(2, grown) == 4)
        let shrunk = try diff(["a", "b", "c", "d"], ["a", "d"])
        #expect(map(3, shrunk) == 1)
    }

    @Test func tooLargeClamps() throws {
        let old = (0..<50).map { "old \($0)" }
        let new = (0..<10).map { "new \($0)" }
        let d = try diff(old, new, cap: 2)
        #expect(d.isTooLarge)
        #expect(map(40, d) == 9)
        #expect(map(3, d) == 3)
    }

    @Test func insertionAtCaretLinePushesCaretLineDown() throws {
        let d = try diff(["a", "b", "c"], ["a", "new", "b", "c"])
        #expect(map(0, d) == 0)
        #expect(map(1, d) == 2)
    }

    @Test func deletionOfCaretLineLandsOnTheLineThatTookItsPlace() throws {
        let d = try diff(["a", "b", "c"], ["a", "c"])
        #expect(map(1, d) == 1)
        #expect(map(2, d) == 1)
    }

    @Test func multipleHunksAboveAccumulate() throws {
        let d = try diff(["a", "b", "c", "d", "e", "f"], ["a", "B", "c", "D1", "D2", "e", "f"])
        #expect(map(2, d) == 2)
        #expect(map(4, d) == 5)
        #expect(map(5, d) == 6)
    }

    @Test func emptyOldTextMapsToTheEnd() throws {
        let d = try LeoReloadDiff(from: "", to: "a\nb")
        #expect(map(0, d) == 1)
    }

    @Test func addedTrailingNewlineKeepsLinesAndAllowsTheNewFinalLine() throws {
        let d = try LeoReloadDiff(from: "a\nb", to: "a\nb\n")
        #expect(d.newLineCount == 3)
        #expect(map(0, d) == 0)
        #expect(map(1, d) == 1)
    }

    @Test func removedTrailingNewlineClampsTheOldFinalLine() throws {
        let d = try LeoReloadDiff(from: "a\nb\n", to: "a\nb")
        #expect(d.newLineCount == 2)
        #expect(map(2, d) == 1)
    }

    @Test func caretOnLastLine() throws {
        let kept = try diff(["a", "b", "c"], ["X", "b", "c"])
        #expect(map(2, kept) == 2)
        let rewritten = try diff(["a", "b", "c"], ["a", "b", "c2", "c3"])
        #expect(map(2, rewritten) == 2)
    }

    @Test func changedNewLinesForInsertModifyAndDelete() throws {
        #expect(try diff(["a", "b"], ["a", "x", "y", "b"]).changedNewLines == [1..<3])
        #expect(try diff(["a", "b", "c"], ["a", "B", "c"]).changedNewLines == [1..<2])
        #expect(try diff(["a", "b", "c"], ["a", "c"]).changedNewLines == [1..<1])
    }

    @Test func identicalTextHasNoChangedLinesAndIsNotTooLarge() throws {
        let d = try diff(["a", "b"], ["a", "b"])
        #expect(d.changedNewLines.isEmpty)
        #expect(!d.isTooLarge)
        #expect(d.newLineCount == 2)
    }

    @Test func tooLargeHasNoChangedLines() throws {
        let d = try diff((0..<50).map { "o\($0)" }, (0..<10).map { "n\($0)" }, cap: 2)
        #expect(d.changedNewLines.isEmpty)
    }

    /// One Myers run serves both the change bars and the mapping: the
    /// reload diff's line changes are the ones `LeoLineDiff` reports.
    @Test(arguments: [
        ("a\nb\nc\n", "a\nX\nc\n"),
        ("a\nb\nc\n", "a\nx\ny\nb\nc\n"),
        ("a\nb\nc\nd\n", "a\nd\n"),
        ("a\r\nb\n", "a\nb"),
        ("", "new\n"),
        ("same\n", "same\n"),
    ])
    func lineDiffMatchesLineDiffChanges(old: String, new: String) throws {
        let d = try LeoReloadDiff(from: old, to: new)
        #expect(d.lineDiff == (try LeoLineDiff.changes(from: old, to: new)))
    }

    @Test func tooLargeLineDiff() throws {
        let d = try diff((0..<50).map { "o\($0)" }, (0..<10).map { "n\($0)" }, cap: 2)
        #expect(d.lineDiff == .tooLarge)
    }
}
