import Foundation
import Testing

@testable import LeoKit

struct LeoHunkClassifierTests {
    /// `count` lines named "line N", with the 1-based `changed` ones suffixed.
    static func file(_ count: Int, changed: Set<Int> = [], suffix: String = "X") -> String {
        count == 0 ? "" : (1...count).map { changed.contains($0) ? "line \($0) \(suffix)\n" : "line \($0)\n" }.joined()
    }

    /// `text` without its 1-based line `number` (the files here are "line N" lines).
    static func deleting(_ number: Int, from text: String) -> String {
        text.replacingOccurrences(of: "line \(number)\n", with: "")
    }

    /// `text` with a new "C" line right after its 1-based line `number`.
    static func insertingC(after number: Int, into text: String) -> String {
        text.replacingOccurrences(of: "line \(number)\n", with: "line \(number)\nC\n")
    }

    /// The hunks of `old` → `new` the way the review builds them (git's -U3 shape).
    static func hunks(_ old: String, _ new: String) throws -> [LeoHunk] {
        guard case .hunks(let hunks) = try LeoHunkBuilder.hunks(old: old, new: new) else { return [] }
        return hunks
    }

    struct OriginCase: CustomTestStringConvertible, Sendable {
        let name: String
        let mergeBase: String
        let head: String
        let worktree: String
        let expected: LeoHunkOrigin
        var testDescription: String { name }
    }

    static let originCases: [OriginCase] = [
        OriginCase(
            name: "committed: HEAD already has the edit",
            mergeBase: file(20), head: file(20, changed: [10]), worktree: file(20, changed: [10]),
            expected: .committed),
        OriginCase(
            name: "uncommitted: HEAD still matches the merge-base",
            mergeBase: file(20), head: file(20), worktree: file(20, changed: [10]),
            expected: .uncommitted),
        OriginCase(
            name: "mixed: the worktree edited a committed edit again",
            mergeBase: file(20), head: file(20, changed: [10], suffix: "Y"), worktree: file(20, changed: [10]),
            expected: .mixed),
        OriginCase(
            name: "committed deletion",
            mergeBase: file(20), head: file(20).replacingOccurrences(of: "line 10\n", with: ""),
            worktree: file(20).replacingOccurrences(of: "line 10\n", with: ""),
            expected: .committed),
        OriginCase(
            name: "uncommitted deletion",
            mergeBase: file(20), head: file(20), worktree: file(20).replacingOccurrences(of: "line 10\n", with: ""),
            expected: .uncommitted),
        OriginCase(
            name: "added file, committed",
            mergeBase: "", head: file(5), worktree: file(5), expected: .committed),
        OriginCase(
            name: "added file, uncommitted",
            mergeBase: "", head: "", worktree: file(5), expected: .uncommitted),
        OriginCase(
            name: "added file, extended after commit",
            mergeBase: "", head: file(3), worktree: file(5), expected: .mixed),
        OriginCase(
            name: "deleted file, committed",
            mergeBase: file(5), head: "", worktree: "", expected: .committed),
        OriginCase(
            name: "deleted file, uncommitted",
            mergeBase: file(5), head: file(5), worktree: "", expected: .uncommitted),
        // A deletion at the very edge of the hunk's changed lines still makes it mixed.
        OriginCase(
            name: "mixed: committed edit, then the line below it deleted",
            mergeBase: file(20), head: file(20, changed: [10]),
            worktree: deleting(11, from: file(20, changed: [10])), expected: .mixed),
        OriginCase(
            name: "mixed: committed edit, then the line above it deleted",
            mergeBase: file(20), head: file(20, changed: [10]),
            worktree: deleting(9, from: file(20, changed: [10])), expected: .mixed),
        OriginCase(
            name: "mixed: committed deletion below, then the line edited",
            mergeBase: file(20), head: deleting(11, from: file(20)),
            worktree: deleting(11, from: file(20, changed: [10])), expected: .mixed),
        OriginCase(
            name: "mixed: committed deletion above, then the line edited",
            mergeBase: file(20), head: deleting(9, from: file(20)),
            worktree: deleting(9, from: file(20, changed: [10])), expected: .mixed),
        OriginCase(
            name: "mixed: committed insert, then a line above it deleted",
            mergeBase: file(20), head: insertingC(after: 15, into: file(20)),
            worktree: deleting(14, from: insertingC(after: 15, into: file(20))), expected: .mixed),
        OriginCase(
            name: "mixed: committed insert, then a line below it deleted",
            mergeBase: file(20), head: insertingC(after: 15, into: file(20)),
            worktree: deleting(16, from: insertingC(after: 15, into: file(20))), expected: .mixed),
    ]

    @Test(arguments: originCases)
    func originTruthTable(_ testCase: OriginCase) throws {
        let hunk = try #require(Self.hunks(testCase.mergeBase, testCase.worktree).first)
        let origin = try LeoHunkClassifier.origin(
            hunk: hunk, mergeBase: testCase.mergeBase, head: testCase.head, worktree: testCase.worktree)
        #expect(origin == testCase.expected)
    }

    @Test func originOfTwoSeparateHunksIsClassifiedPerHunk() throws {
        let mergeBase = Self.file(60)
        let head = Self.file(60, changed: [5])
        let worktree = Self.file(60, changed: [5, 50])
        let hunks = try Self.hunks(mergeBase, worktree)
        #expect(hunks.count == 2)
        let origins = try hunks.map {
            try LeoHunkClassifier.origin(hunk: $0, mergeBase: mergeBase, head: head, worktree: worktree)
        }
        #expect(origins == [.committed, .uncommitted])
    }

    struct StageCase: CustomTestStringConvertible, Sendable {
        let name: String
        let head: String
        let index: String
        let worktree: String
        let expected: LeoHunkStageState
        var testDescription: String { name }
    }

    static let stageCases: [StageCase] = [
        StageCase(
            name: "staged", head: file(20), index: file(20, changed: [10]), worktree: file(20, changed: [10]),
            expected: .staged),
        StageCase(
            name: "unstaged", head: file(20), index: file(20), worktree: file(20, changed: [10]),
            expected: .unstaged),
        StageCase(
            name: "partly: the staged edit was edited again",
            head: file(20), index: file(20, changed: [10], suffix: "Y"), worktree: file(20, changed: [10]),
            expected: .partly),
        // A deletion at the very edge of the hunk's changed lines still makes it partly staged.
        StageCase(
            name: "partly: staged edit, then the line below it deleted",
            head: file(20), index: file(20, changed: [10]),
            worktree: deleting(11, from: file(20, changed: [10])), expected: .partly),
        StageCase(
            name: "partly: staged edit, then the line above it deleted",
            head: file(20), index: file(20, changed: [10]),
            worktree: deleting(9, from: file(20, changed: [10])), expected: .partly),
        StageCase(
            name: "partly: staged deletion below, then the line edited",
            head: file(20), index: deleting(11, from: file(20)),
            worktree: deleting(11, from: file(20, changed: [10])), expected: .partly),
        StageCase(
            name: "partly: staged deletion above, then the line edited",
            head: file(20), index: deleting(9, from: file(20)),
            worktree: deleting(9, from: file(20, changed: [10])), expected: .partly),
        StageCase(
            name: "partly: staged insert, then a line above it deleted",
            head: file(20), index: insertingC(after: 15, into: file(20)),
            worktree: deleting(14, from: insertingC(after: 15, into: file(20))), expected: .partly),
        StageCase(
            name: "partly: staged insert, then a line below it deleted",
            head: file(20), index: insertingC(after: 15, into: file(20)),
            worktree: deleting(16, from: insertingC(after: 15, into: file(20))), expected: .partly),
    ]

    @Test(arguments: stageCases)
    func stageStateTruthTable(_ testCase: StageCase) throws {
        let hunk = try #require(Self.hunks(testCase.head, testCase.worktree).first)
        let state = try LeoHunkClassifier.stageState(
            hunk: hunk, head: testCase.head, index: testCase.index, worktree: testCase.worktree)
        #expect(state == testCase.expected)
    }

    /// A deletion that is not at the hunk's edge, with an unchanged line between, is not part of it.
    @Test func deletionOneLineBeyondTheEdgeDoesNotTouchTheHunk() throws {
        let head = Self.file(20, changed: [10])
        let worktree = Self.deleting(12, from: head)
        // Line 10 (0-based 9) was edited; line 11 is unchanged; line 12 is gone.
        let span = LeoHunkClassifier.ChangedSpan(range: 9..<10, removalAtLowerEdge: true, removalAtUpperEdge: true)
        let relation = try LeoHunkClassifier.relation(base: Self.file(20), middle: head, tip: worktree, span: span)
        #expect(relation == .tipEqual)
    }

    /// Uncommitted edits above a committed hunk move it down in the worktree; blame runs on HEAD,
    /// so the lines handed to `newestCommit` must be the HEAD lines.
    @Test func headRangeShiftsPastUncommittedEditsAbove() throws {
        let mergeBase = Self.file(30)
        let head = Self.file(30, changed: [20])
        // Three uncommitted lines inserted at the top push the committed edit to W line 23.
        let worktree = "new a\nnew b\nnew c\n" + head
        let hunks = try Self.hunks(mergeBase, worktree)
        let committed = try #require(hunks.last)
        #expect(try LeoHunkClassifier.origin(hunk: committed, mergeBase: mergeBase, head: head, worktree: worktree) == .committed)
        #expect(try LeoHunkClassifier.headRange(of: committed, head: head, worktree: worktree) == 20...20)
    }

    @Test func headRangeOfAPureDeletionIsNil() throws {
        let head = Self.file(10).replacingOccurrences(of: "line 5\n", with: "")
        let hunk = try #require(Self.hunks(Self.file(10), head).first)
        #expect(try LeoHunkClassifier.headRange(of: hunk, head: head, worktree: head) == nil)
    }
}
