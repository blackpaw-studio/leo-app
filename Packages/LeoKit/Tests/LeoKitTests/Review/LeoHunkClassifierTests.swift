import Foundation
import Testing

@testable import LeoKit

struct LeoHunkClassifierTests {
    /// `count` lines named "line N", with the 1-based `changed` ones suffixed.
    static func file(_ count: Int, changed: Set<Int> = [], suffix: String = "X") -> String {
        count == 0 ? "" : (1...count).map { changed.contains($0) ? "line \($0) \(suffix)\n" : "line \($0)\n" }.joined()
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

    @Test(arguments: [
        ("staged", Self.file(20, changed: [10]), Self.file(20, changed: [10]), LeoHunkStageState.staged),
        ("unstaged", Self.file(20), Self.file(20, changed: [10]), LeoHunkStageState.unstaged),
        ("partly", Self.file(20, changed: [10], suffix: "Y"), Self.file(20, changed: [10]), LeoHunkStageState.partly),
    ])
    func stageStateTruthTable(_ name: String, _ index: String, _ worktree: String, _ expected: LeoHunkStageState) throws {
        let head = Self.file(20)
        let hunk = try #require(Self.hunks(head, worktree).first)
        let state = try LeoHunkClassifier.stageState(hunk: hunk, head: head, index: index, worktree: worktree)
        #expect(state == expected, Comment(rawValue: name))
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
