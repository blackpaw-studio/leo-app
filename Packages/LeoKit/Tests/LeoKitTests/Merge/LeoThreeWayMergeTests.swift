import Testing

@testable import LeoKit

/// Shorthand for an expected chunk: kind, then line ranges in base, mine and theirs.
func chunk(_ kind: LeoMergeChunk.Kind, _ base: Range<Int>, _ mine: Range<Int>, _ theirs: Range<Int>) -> LeoMergeChunk {
    LeoMergeChunk(kind: kind, base: base, mine: mine, theirs: theirs)
}

/// The conflict kind for the n-th conflict (0-based) in a result.
func conflict(_ index: Int) -> LeoMergeChunk.Kind { .conflict(LeoMergeResult.ConflictID(index: index)) }

func conflictID(_ index: Int) -> LeoMergeResult.ConflictID { LeoMergeResult.ConflictID(index: index) }

struct LeoThreeWayMergeTests {
    private func merge(_ base: String, _ mine: String, _ theirs: String, cap: Int? = nil) throws -> LeoMergeResult {
        try LeoThreeWayMerge.merge(
            base: base, mine: mine, theirs: theirs,
            maxEditDistance: cap ?? LeoLineDiff.defaultMaxEditDistance)
    }

    @Test("edits on both sides that don't touch are both applied, with line ranges on every side")
    func nonOverlappingEditsBothApplied() throws {
        let simple = try merge("a\nb\nc\nd\ne\n", "A\nb\nc\nd\ne\n", "a\nb\nc\nd\nE\n")
        #expect(simple.chunks == [
            chunk(.mine, 0..<1, 0..<1, 0..<1),
            chunk(.unchanged, 1..<4, 1..<4, 1..<4),
            chunk(.theirs, 4..<5, 4..<5, 4..<5),
        ])
        #expect(simple.conflicts.isEmpty)
        #expect(simple.text(choosing: [:]) == "A\nb\nc\nd\nE\n")

        // Mine inserts two lines, theirs deletes the last: ranges shift per side.
        let shifted = try merge("a\nb\nc\nd\ne\n", "a\nX\nY\nb\nc\nd\ne\n", "a\nb\nc\nd\n")
        #expect(shifted.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(.mine, 1..<1, 1..<3, 1..<1),
            chunk(.unchanged, 1..<4, 3..<6, 1..<4),
            chunk(.theirs, 4..<5, 6..<7, 4..<4),
        ])
        #expect(shifted.text(choosing: [:]) == "a\nX\nY\nb\nc\nd\n")
    }

    @Test("the same change on both sides is one .both chunk, not a conflict")
    func identicalEditsAreBoth() throws {
        let result = try merge("a\nb\nc\n", "a\nB\nc\n", "a\nB\nc\n")
        #expect(result.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(.both, 1..<2, 1..<2, 1..<2),
            chunk(.unchanged, 2..<3, 2..<3, 2..<3),
        ])
        #expect(result.conflicts.isEmpty)
        #expect(result.text(choosing: [:]) == "a\nB\nc\n")
    }

    @Test("edits on adjacent lines conflict, as in diff3")
    func adjacentLineEditsConflict() throws {
        let result = try merge("a\nb\nc\nd\n", "a\nB\nc\nd\n", "a\nb\nC\nd\n")
        #expect(result.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(conflict(0), 1..<3, 1..<3, 1..<3),
            chunk(.unchanged, 3..<4, 3..<4, 3..<4),
        ])
        #expect(result.text(choosing: [conflictID(0): .mine]) == "a\nB\nc\nd\n")
        #expect(result.text(choosing: [conflictID(0): .theirs]) == "a\nb\nC\nd\n")
    }

    @Test("different insertions at the same spot conflict")
    func insertAtSameSpotConflicts() throws {
        let result = try merge("a\nb\n", "a\nX\nb\n", "a\nY\nb\n")
        #expect(result.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(conflict(0), 1..<1, 1..<2, 1..<2),
            chunk(.unchanged, 1..<2, 2..<3, 2..<3),
        ])
        #expect(result.text(choosing: [conflictID(0): .mineThenTheirs]) == "a\nX\nY\nb\n")
    }

    @Test("deleting a line the other side modified conflicts")
    func deleteVsModifyConflicts() throws {
        let result = try merge("a\nb\nc\n", "a\nc\n", "a\nB\nc\n")
        #expect(result.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(conflict(0), 1..<2, 1..<1, 1..<2),
            chunk(.unchanged, 2..<3, 1..<2, 2..<3),
        ])
        #expect(result.text(choosing: [conflictID(0): .mine]) == "a\nc\n")
        #expect(result.text(choosing: [conflictID(0): .theirs]) == "a\nB\nc\n")
    }

    @Test("an empty base: different content conflicts, the same content is .both, one side alone is taken")
    func emptyBase() throws {
        let different = try merge("", "x\n", "y\n")
        #expect(different.chunks == [chunk(conflict(0), 0..<0, 0..<1, 0..<1)])
        #expect(different.text(choosing: [conflictID(0): .theirs]) == "y\n")

        let same = try merge("", "x\n", "x\n")
        #expect(same.chunks == [chunk(.both, 0..<0, 0..<1, 0..<1)])
        #expect(same.text(choosing: [:]) == "x\n")

        let theirsOnly = try merge("", "", "y\n")
        #expect(theirsOnly.chunks == [chunk(.theirs, 0..<0, 0..<0, 0..<1)])
        #expect(theirsOnly.text(choosing: [:]) == "y\n")

        #expect(try merge("", "", "").chunks == [])
        #expect(try merge("", "", "").text(choosing: [:]) == "")
    }

    @Test("the final newline follows the side that supplied the last line; a missing one is not a line change")
    func finalNewlineFollowsItsSide() throws {
        // Untouched mine gives back theirs exactly, dropped final newline included; and the reverse.
        #expect(Array(try merge("a\nb\n", "a\nb\n", "a\nB").text(choosing: [:]).utf8) == Array("a\nB".utf8))
        #expect(Array(try merge("a\nb\n", "a\nB", "a\nb\n").text(choosing: [:]).utf8) == Array("a\nB".utf8))
        #expect(Array(try merge("a\nb", "a\nb", "a\nB\n").text(choosing: [:]).utf8) == Array("a\nB\n".utf8))
        #expect(Array(try merge("a\nb", "a\nB\n", "a\nb").text(choosing: [:]).utf8) == Array("a\nB\n".utf8))

        // An unchanged last line: whichever side changed the flag from base wins.
        let mineDropped = try merge("a\nb\n", "a\nb", "A\nb\n")
        #expect(mineDropped.chunks == [
            chunk(.theirs, 0..<1, 0..<1, 0..<1),
            chunk(.unchanged, 1..<2, 1..<2, 1..<2),
        ])
        #expect(mineDropped.text(choosing: [:]) == "A\nb")
        #expect(try merge("a\nb\n", "A\nb\n", "a\nb").text(choosing: [:]) == "A\nb")
        #expect(try merge("a\nb", "a\nb\n", "A\nb").text(choosing: [:]) == "A\nb\n")
        #expect(try merge("a\nb", "A\nb", "a\nb\n").text(choosing: [:]) == "A\nb\n")

        // A .both last line uses the same rule.
        #expect(try merge("a\nb\n", "a\nB", "a\nB\n").text(choosing: [:]) == "a\nB")

        // Neither side touches the flag: base's is kept.
        #expect(try merge("a\nm\nb", "A\nm\nb", "a\nm\nB").text(choosing: [:]) == "A\nm\nB")
        #expect(try merge("a\nm\nb\n", "A\nm\nb\n", "a\nm\nB\n").text(choosing: [:]) == "A\nm\nB\n")

        // Mine deleted the last line, keeping the newline on the line before it.
        #expect(try merge("a\nb\nc", "a\nb\n", "A\nb\nc").text(choosing: [:]) == "A\nb\n")

        // A line that ended the file without a newline gets one when a line follows it.
        #expect(try merge("a\nz", "a\nz\nb", "A\nz").text(choosing: [:]) == "A\nz\nb")
    }

    @Test("a side's final-newline flag applies only to that side's own last line")
    func finalNewlineFlagOnlyOnTheSidesLastLine() throws {
        // Theirs deleted the last line; mine only dropped the newline after it. The surviving
        // line is followed by a newline on both sides, so it keeps one.
        let theirsDeleted = try merge("b\nc\n", "b\nc", "b\n")
        #expect(theirsDeleted.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(.theirs, 1..<2, 1..<2, 1..<1),
        ])
        #expect(Array(theirsDeleted.text(choosing: [:]).utf8) == Array("b\n".utf8))
        // The reverse: mine deleted it, theirs dropped the newline after it.
        #expect(Array(try merge("b\nc\n", "b\n", "b\nc").text(choosing: [:]).utf8) == Array("b\n".utf8))
        // The deleting side's own flag still wins when the surviving line is its last line.
        #expect(Array(try merge("b\nc\n", "b", "b\nc\n").text(choosing: [:]).utf8) == Array("b".utf8))
        #expect(Array(try merge("b\nc\n", "b\nc\n", "b").text(choosing: [:]).utf8) == Array("b".utf8))
    }

    @Test("an ending-only change on mine is not kept: endings follow theirs and it never conflicts")
    func mineEndingOnlyChangeFollowsTheirs() throws {
        // Leo has no convert-line-endings command and typed newlines are LF, so the merge
        // normalises mine's lines to the file's (theirs') convention instead of keeping them.
        let converted = try merge("a\nb\nc\n", "a\r\nb\r\nc\r\n", "a\nB\nc\n")
        #expect(converted.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(.theirs, 1..<2, 1..<2, 1..<2),
            chunk(.unchanged, 2..<3, 2..<3, 2..<3),
        ])
        #expect(converted.conflicts.isEmpty)
        #expect(Array(converted.text(choosing: [:]).utf8) == Array("a\nB\nc\n".utf8))
        #expect(Array(try merge("a\nb\n", "a\r\nb\r\n", "a\nb\n").text(choosing: [:]).utf8) == Array("a\nb\n".utf8))
    }

    @Test("line endings follow theirs; an ending-only difference is not a change")
    func crlfFollowsTheirs() throws {
        // The agent converted CRLF to LF and edited the last line.
        let toLF = try merge("a\r\nb\r\nc\r\n", "A\r\nb\r\nc\r\n", "a\nb\nC\n")
        #expect(toLF.chunks == [
            chunk(.mine, 0..<1, 0..<1, 0..<1),
            chunk(.unchanged, 1..<2, 1..<2, 1..<2),
            chunk(.theirs, 2..<3, 2..<3, 2..<3),
        ])
        #expect(toLF.text(choosing: [:]) == "A\nb\nC\n")

        // The agent converted LF to CRLF.
        #expect(try merge("a\nb\nc\n", "A\nb\nc\n", "a\r\nb\r\nC\r\n").text(choosing: [:]) == "A\r\nb\r\nC\r\n")

        // Mixed theirs: theirs' own lines keep their endings, others take its majority.
        #expect(try merge("a\nb\nc\n", "A\nb\nc\n", "a\r\nb\nc\r\n").text(choosing: [:]) == "A\r\nb\nc\r\n")

        // Theirs has no line break at all: fall back to mine's endings.
        #expect(try merge("a", "a\r\nb\r\n", "a").text(choosing: [:]) == "a\r\nb\r\n")
    }

    @Test("past the edit-distance cap the whole file is one conflict, flagged too large")
    func overCapIsTooLarge() throws {
        let base = "1\n2\n3\n4\n5\n6\n"
        let mine = "1\nX\n3\nY\n5\n6\n"
        let theirs = "A\n2\nB\n4\nC\n6\nD\n"
        #expect(try merge(base, mine, theirs).isTooLarge == false)

        let large = try merge(base, mine, theirs, cap: 2)
        #expect(large.isTooLarge)
        #expect(large.chunks == [chunk(conflict(0), 0..<6, 0..<6, 0..<7)])
        #expect(large.text(choosing: [conflictID(0): .mine]) == mine)
        #expect(large.text(choosing: [conflictID(0): .theirs]) == theirs)

        // Only theirs is over the cap and mine is untouched: take theirs whole, no conflict.
        let theirsOnly = try merge(base, base, theirs, cap: 2)
        #expect(theirsOnly.isTooLarge)
        #expect(theirsOnly.chunks == [chunk(.theirs, 0..<6, 0..<6, 0..<7)])
        #expect(theirsOnly.text(choosing: [:]) == theirs)

        // Over the cap, the final newline still follows the side that supplied the last line.
        let unterminated = "A\n2\nB\n4\nC\n6\nD"
        #expect(Array(try merge(base, base, unterminated, cap: 2).text(choosing: [:]).utf8) == Array(unterminated.utf8))
        #expect(Array(try merge(base, "1\nX\n3\nY", base, cap: 2).text(choosing: [:]).utf8) == Array("1\nX\n3\nY".utf8))
        let flags = try merge(base, mine, unterminated, cap: 2)
        #expect(flags.text(choosing: [conflictID(0): .theirs]) == unterminated)
        #expect(flags.text(choosing: [conflictID(0): .mine]) == mine)
        #expect(flags.text(choosing: [conflictID(0): .mineThenTheirs]) == mine + unterminated)
    }

    @Test("both sides deleting the same lines is .both")
    func bothDeleteSameLinesIsBoth() throws {
        let result = try merge("a\nb\nc\nd\ne\nf\n", "a\nd\ne\nF\n", "a\nd\ne\nf\n")
        #expect(result.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(.both, 1..<3, 1..<1, 1..<1),
            chunk(.unchanged, 3..<5, 1..<3, 1..<3),
            chunk(.mine, 5..<6, 3..<4, 3..<4),
        ])
        #expect(result.conflicts.isEmpty)
        #expect(result.text(choosing: [:]) == "a\nd\ne\nF\n")
    }

    @Test("a conflict on a last line without a final newline renders every choice cleanly")
    func conflictAtEOFWithoutTrailingNewline() throws {
        let result = try merge("a\nb", "a\nB", "a\nC")
        #expect(result.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(conflict(0), 1..<2, 1..<2, 1..<2),
        ])
        #expect(result.text(choosing: [conflictID(0): .mine]) == "a\nB")
        #expect(result.text(choosing: [conflictID(0): .theirs]) == "a\nC")
        #expect(result.text(choosing: [conflictID(0): .mineThenTheirs]) == "a\nB\nC")

        // Only theirs has the final newline: the flag follows the chosen side, and theirs for mine-then-theirs.
        let theirsTerminated = try merge("a\nb", "a\nB", "a\nC\n")
        #expect(theirsTerminated.text(choosing: [conflictID(0): .mine]) == "a\nB")
        #expect(theirsTerminated.text(choosing: [conflictID(0): .theirs]) == "a\nC\n")
        #expect(theirsTerminated.text(choosing: [conflictID(0): .mineThenTheirs]) == "a\nB\nC\n")

        // Only mine has it.
        let mineTerminated = try merge("a\nb", "a\nB\n", "a\nC")
        #expect(mineTerminated.text(choosing: [conflictID(0): .mine]) == "a\nB\n")
        #expect(mineTerminated.text(choosing: [conflictID(0): .theirs]) == "a\nC")
        #expect(mineTerminated.text(choosing: [conflictID(0): .mineThenTheirs]) == "a\nB\nC")

        // Mine-then-theirs with an empty theirs side ends on mine's line, so mine's flag.
        let theirsDeleted = try merge("a\nb", "a\nB\n", "a\n")
        #expect(theirsDeleted.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(conflict(0), 1..<2, 1..<2, 1..<1),
        ])
        #expect(theirsDeleted.text(choosing: [conflictID(0): .mineThenTheirs]) == "a\nB\n")
    }

    @Test("mixed CRLF and LF in mine: ending-only lines are unchanged, real edits merge, output follows theirs")
    func mixedLineEndingsInMine() throws {
        let result = try merge("a\nb\nc\nd\n", "a\r\nB\nc\r\nd\n", "a\nb\nc\nD\n")
        #expect(result.chunks == [
            chunk(.unchanged, 0..<1, 0..<1, 0..<1),
            chunk(.mine, 1..<2, 1..<2, 1..<2),
            chunk(.unchanged, 2..<3, 2..<3, 2..<3),
            chunk(.theirs, 3..<4, 3..<4, 3..<4),
        ])
        #expect(result.conflicts.isEmpty)
        #expect(result.text(choosing: [:]) == "a\nB\nc\nD\n")
    }
}

struct LeoMergeResultTextTests {
    /// Two conflicts (lines 2 and 5) between an auto-merged edit on each side (lines 0 and 8).
    private let result = try? LeoThreeWayMerge.merge(
        base: "a\nb\nc\nd\ne\nf\ng\nh\ni\n",
        mine: "A\nb\nc1\nd\ne\nf1\ng\nh\ni\n",
        theirs: "a\nb\nc2\nd\ne\nf2\ng\nh\nI\n")

    @Test("choices pick mine, theirs, or mine then theirs per conflict; auto-merged chunks are always in")
    func choosingMineTheirsAndBoth() throws {
        let result = try #require(result)
        #expect(result.conflicts == [conflictID(0), conflictID(1)])
        #expect(result.text(choosing: [conflictID(0): .mine, conflictID(1): .theirs]) == "A\nb\nc1\nd\ne\nf2\ng\nh\nI\n")
        #expect(result.text(choosing: [conflictID(0): .theirs, conflictID(1): .mine]) == "A\nb\nc2\nd\ne\nf1\ng\nh\nI\n")
        #expect(result.text(choosing: [conflictID(0): .mineThenTheirs, conflictID(1): .mineThenTheirs])
            == "A\nb\nc1\nc2\nd\ne\nf1\nf2\ng\nh\nI\n")
    }

    @Test("a conflict absent from the choices is unresolved and renders your side")
    func unresolvedConflictIsAbsentFromChoices() throws {
        let result = try #require(result)
        #expect(result.text(choosing: [:]) == "A\nb\nc1\nd\ne\nf1\ng\nh\nI\n")
        #expect(result.text(choosing: [conflictID(1): .theirs]) == "A\nb\nc1\nd\ne\nf2\ng\nh\nI\n")
    }
}
