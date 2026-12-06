import Foundation
import Testing

@testable import LeoKit

struct LeoHunkBuilderTests {
    static let versions = LeoGitFixtures.versions()

    static func text(_ lines: [String], eol: String = "\n", finalNewline: Bool = true) -> String {
        lines.joined(separator: eol) + (finalNewline && !lines.isEmpty ? eol : "")
    }

    static func numbered(_ count: Int, replacing changed: Set<Int> = [], prefix: String = "line") -> String {
        text((1...count).map { changed.contains($0) ? "\(prefix) \($0) CHANGED" : "\(prefix) \($0)" })
    }

    static func build(_ old: String, _ new: String, context: Int = 3) throws -> [LeoHunk] {
        switch try LeoHunkBuilder.hunks(old: old, new: new, context: context) {
        case .hunks(let hunks): return hunks
        case .tooLarge: Issue.record("unexpected .tooLarge"); return []
        }
    }

    /// Reconstructs the file bytes a unified diff's old (or new) side shows, from the hunks alone.
    static func ranges(_ hunks: [LeoHunk]) -> [[Int]] {
        hunks.map { [$0.oldStart, $0.oldCount, $0.newStart, $0.newCount] }
    }

    // MARK: Git parity

    /// The expected hunks are the ones git printed; the inputs are rebuilt from those hunks'
    /// own old and new sides, so the builder must reproduce git's ranges and line numbering.
    @Test(arguments: versions, ["modify.txt", "func.c", "oneline.txt", "delete.txt", "noeol.txt", "crlf.txt", "rename-edit-new.txt"])
    func matchesGitU3RangesOnFixtures(version: String, name: String) throws {
        let parsed = try LeoUnifiedDiffParser.parse(LeoGitFixtures.data(version, "diffcases.diff-head"))
        let git = try #require(parsed.first { $0.path == name })
        let (old, new) = Self.sides(of: git.hunks)
        let built = try Self.build(old, new)
        #expect(built.map(\.oldStart) == git.hunks.map(\.oldStart))
        #expect(built.map(\.oldCount) == git.hunks.map(\.oldCount))
        #expect(built.map(\.newStart) == git.hunks.map(\.newStart))
        #expect(built.map(\.newCount) == git.hunks.map(\.newCount))
        #expect(built.map { $0.lines.map(\.kind) } == git.hunks.map { $0.lines.map(\.kind) })
        #expect(built.map { $0.lines.map(\.text) } == git.hunks.map { $0.lines.map(\.text) })
        #expect(built.map { $0.lines.map(\.oldNumber) } == git.hunks.map { $0.lines.map(\.oldNumber) })
        #expect(built.map { $0.lines.map(\.newNumber) } == git.hunks.map { $0.lines.map(\.newNumber) })
    }

    /// Old and new file text implied by git's hunks, with unnamed filler lines where git elided
    /// unchanged lines, so line numbers stay where git put them.
    static func sides(of hunks: [LeoHunk]) -> (old: String, new: String) {
        var old = ""
        var new = ""
        var oldNext = 1
        var newNext = 1
        func lineEnd(_ text: String, _ hasNewline: Bool) -> String { text + (hasNewline ? "\n" : "") }
        for hunk in hunks {
            let oldBegin = hunk.oldCount == 0 ? hunk.oldStart + 1 : hunk.oldStart
            let newBegin = hunk.newCount == 0 ? hunk.newStart + 1 : hunk.newStart
            // Unchanged lines git elided between hunks are common to both sides.
            for index in 0..<max(0, oldBegin - oldNext) {
                let filler = "filler \(oldNext + index)\n"
                old += filler; new += filler
            }
            newNext += max(0, oldBegin - oldNext)
            oldNext = max(oldNext, oldBegin)
            for (index, line) in hunk.lines.enumerated() {
                let hasNewline = !(hunk.lines[safe: index + 1]?.kind == .noNewlineMarker)
                switch line.kind {
                case .context: old += lineEnd(line.text, hasNewline); new += lineEnd(line.text, hasNewline)
                case .removed: old += lineEnd(line.text, hasNewline)
                case .added: new += lineEnd(line.text, hasNewline)
                case .noNewlineMarker: break
                }
                switch line.kind {
                case .context: oldNext += 1; newNext += 1
                case .removed: oldNext += 1
                case .added: newNext += 1
                case .noNewlineMarker: break
                }
            }
        }
        return (old, new)
    }

    // MARK: Edge cases

    @Test func allAddedFromEmptyOld() throws {
        let hunks = try Self.build("", Self.text(["a", "b", "c"]))
        #expect(Self.ranges(hunks) == [[0, 0, 1, 3]])
        #expect(hunks[0].lines.map(\.kind) == [.added, .added, .added])
        #expect(hunks[0].lines.map(\.newNumber) == [1, 2, 3])
        #expect(hunks[0].lines.map(\.oldNumber) == [nil, nil, nil])
    }

    @Test func allRemovedToEmptyNew() throws {
        let hunks = try Self.build(Self.text(["a", "b"]), "")
        #expect(Self.ranges(hunks) == [[1, 2, 0, 0]])
        #expect(hunks[0].lines.map(\.kind) == [.removed, .removed])
    }

    @Test func identicalTextsHaveNoHunks() throws {
        #expect(try Self.build("a\nb\n", "a\nb\n").isEmpty)
        #expect(try Self.build("", "").isEmpty)
    }

    @Test func noNewlineAtEOFKept() throws {
        // Old lacks the final newline, new has it: the same text on the last line still differs.
        let hunks = try Self.build("a\nb\nc", "a\nb\nc\n")
        let lines = hunks[0].lines
        #expect(lines.map(\.kind) == [.context, .context, .removed, .noNewlineMarker, .added])
        #expect(lines[2].text == "c" && lines[3].text == "\\ No newline at end of file")
        #expect(lines[2].oldNumber == 3 && lines[4].newNumber == 3)
        #expect(lines[3].oldNumber == nil && lines[3].newNumber == nil)
    }

    @Test func markerFollowsAnAddedLastLineWithoutNewline() throws {
        let hunks = try Self.build("a\n", "a\nb")
        #expect(hunks[0].lines.map(\.kind) == [.context, .added, .noNewlineMarker])
    }

    @Test func crlfLinesKeepCR() throws {
        let old = Self.text(["one", "two", "three"], eol: "\r\n")
        let new = Self.text(["one", "TWO", "three"], eol: "\r\n")
        let lines = try Self.build(old, new)[0].lines
        #expect(lines.map(\.text) == ["one\r", "two\r", "TWO\r", "three\r"])
        #expect(lines.map(\.kind) == [.context, .removed, .added, .context])
    }

    @Test func lfToCrlfIsAChange() throws {
        let lines = try Self.build("a\n", "a\r\n")[0].lines
        #expect(lines.map(\.kind) == [.removed, .added])
        #expect(lines.map(\.text) == ["a", "a\r"])
    }

    @Test func changesWithin6LinesMergeIntoOneHunk() throws {
        // Changes on lines 5 and 12 leave 6 unchanged lines between them: one hunk, as in git.
        let merged = try Self.build(Self.numbered(30), Self.numbered(30, replacing: [5, 12]))
        #expect(Self.ranges(merged) == [[2, 14, 2, 14]])
        // One more unchanged line (changes on 5 and 13) splits them.
        let split = try Self.build(Self.numbered(30), Self.numbered(30, replacing: [5, 13]))
        #expect(Self.ranges(split) == [[2, 7, 2, 7], [10, 7, 10, 7]])
    }

    @Test func contextIsClampedAtFileEdges() throws {
        let hunks = try Self.build(Self.numbered(5), Self.numbered(5, replacing: [1]))
        #expect(Self.ranges(hunks) == [[1, 4, 1, 4]])
    }

    @Test func insertionNumbersFollowTheShiftedSide() throws {
        let old = Self.numbered(20)
        let new = old.replacingOccurrences(of: "line 10\n", with: "line 10\nnew a\nnew b\n")
        let hunks = try Self.build(old, new)
        #expect(Self.ranges(hunks) == [[8, 6, 8, 8]])
        let added = hunks[0].lines.filter { $0.kind == .added }
        #expect(added.map(\.newNumber) == [11, 12])
    }

    @Test func contextOfZeroGivesBareChanges() throws {
        let hunks = try Self.build(Self.numbered(10), Self.numbered(10, replacing: [4]), context: 0)
        #expect(Self.ranges(hunks) == [[4, 1, 4, 1]])
    }

    @Test func pureDeletionReportsTheLineBefore() throws {
        let old = Self.numbered(10)
        let new = old.replacingOccurrences(of: "line 5\n", with: "")
        let hunks = try Self.build(old, new, context: 0)
        #expect(Self.ranges(hunks) == [[5, 1, 4, 0]])
    }

    @Test func editCapReturnsTooLarge() throws {
        let old = Self.text((0..<40).map { "old \($0)" })
        let new = Self.text((0..<40).map { "new \($0)" })
        #expect(try LeoHunkBuilder.hunks(old: old, new: new, maxEditDistance: 10) == .tooLarge)
        #expect(try LeoHunkBuilder.hunks(old: old, new: new) != .tooLarge)
    }

    // MARK: Ignoring whitespace (git diff -w)

    @Test func ignoringWhitespaceSkipsWhitespaceOnlyChanges() throws {
        let old = Self.text(["func a() {", "  let x = 1", "  return x", "}"])
        let new = Self.text(["func a() {", "    let x = 1", "    return x", "}", "let added = 2"])
        guard case .hunks(let hunks) = try LeoHunkBuilder.hunks(old: old, new: new, ignoringWhitespace: true) else {
            Issue.record("unexpected .tooLarge")
            return
        }
        try #require(hunks.count == 1)
        let changed = hunks[0].lines.filter { $0.kind != .context }
        #expect(changed.map(\.text) == ["let added = 2"])
        #expect(changed.map(\.kind) == [.added])
        // A context line that differs only in whitespace shows the new text, as git -w prints it.
        #expect(hunks[0].lines.contains { $0.kind == .context && $0.text == "    return x" })
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
