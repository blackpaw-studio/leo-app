import Foundation
import Testing

@testable import LeoKit

/// Reverting one shown hunk: a committed one goes back to the diff's base, an
/// uncommitted (or mixed) one in All changes only to HEAD.
struct LeoHunkRevertTextTests {
    private static func lines(_ range: ClosedRange<Int>, replacing: [Int: String] = [:], inserting: [Int: [String]] = [:]) -> String {
        range.flatMap { number -> [String] in (inserting[number] ?? []) + [replacing[number] ?? "line \(number)"] }
            .joined(separator: "\n") + "\n"
    }

    private static func hunks(_ old: String, _ new: String) throws -> [LeoHunk] {
        guard case .hunks(let found) = try LeoHunkBuilder.hunks(old: old, new: new) else { return [] }
        return found
    }

    @Test func committedHunkGoesBackToTheBase() throws {
        let base = Self.lines(1...30)
        let worktree = Self.lines(1...30, replacing: [10: "ten"])
        let hunk = try #require(try Self.hunks(base, worktree).first)

        let reverted = LeoHunkRevert.revert(hunk, base: base, head: nil, shown: worktree, current: worktree)
        #expect(reverted == .applied(base))
    }

    @Test func uncommittedHunkGoesBackOnlyToHead() throws {
        // Committed: line 10 became "ten". Then, uncommitted, line 11 became "eleven".
        // In All changes both sit in one hunk against the merge-base.
        let mergeBase = Self.lines(1...30)
        let head = Self.lines(1...30, replacing: [10: "ten"])
        let worktree = Self.lines(1...30, replacing: [10: "ten", 11: "eleven"])
        let shown = try Self.hunks(mergeBase, worktree)
        try #require(shown.count == 1)

        let reverted = LeoHunkRevert.revert(shown[0], base: mergeBase, head: head, shown: worktree, current: worktree)
        #expect(reverted == .applied(head), "the committed line stays; only the uncommitted edit goes")
    }

    @Test func uncommittedRevertLeavesOtherUncommittedHunksAlone() throws {
        let head = Self.lines(1...60)
        let worktree = Self.lines(1...60, replacing: [10: "ten", 50: "fifty"])
        let shown = try Self.hunks(head, worktree)
        try #require(shown.count == 2)

        let reverted = LeoHunkRevert.revert(shown[1], base: head, head: head, shown: worktree, current: worktree)
        #expect(reverted == .applied(Self.lines(1...60, replacing: [10: "ten"])))
    }

    @Test func uncommittedRevertOfAPureInsertion() throws {
        let head = Self.lines(1...30)
        let worktree = Self.lines(1...30, inserting: [12: ["added a", "added b"]])
        let hunk = try #require(try Self.hunks(head, worktree).first)

        #expect(LeoHunkRevert.revert(hunk, base: head, head: head, shown: worktree, current: worktree) == .applied(head))
    }

    @Test func uncommittedRevertOfAPureDeletion() throws {
        let head = Self.lines(1...30)
        let worktree = head.replacingOccurrences(of: "line 12\nline 13\n", with: "")
        let hunk = try #require(try Self.hunks(head, worktree).first)

        #expect(LeoHunkRevert.revert(hunk, base: head, head: head, shown: worktree, current: worktree) == .applied(head))
    }

    @Test func aHunkWithNoEditsSinceHeadNoLongerApplies() throws {
        // HEAD already has the worktree's lines: nothing uncommitted to undo.
        let mergeBase = Self.lines(1...30)
        let worktree = Self.lines(1...30, replacing: [10: "ten"])
        let hunk = try #require(try Self.hunks(mergeBase, worktree).first)

        #expect(LeoHunkRevert.revert(hunk, base: mergeBase, head: worktree, shown: worktree, current: worktree) == .noLongerApplies)
    }

    @Test func aChangedHunkNoLongerApplies() throws {
        let base = Self.lines(1...30)
        let shown = Self.lines(1...30, replacing: [10: "ten"])
        let hunk = try #require(try Self.hunks(base, shown).first)
        let current = Self.lines(1...30, replacing: [10: "TEN!"])

        #expect(LeoHunkRevert.revert(hunk, base: base, head: nil, shown: shown, current: current) == .noLongerApplies)
        #expect(LeoHunkRevert.revert(hunk, base: base, head: base, shown: shown, current: current) == .noLongerApplies)
    }

    @Test func uncommittedRevertFollowsLinesAddedAbove() throws {
        let head = Self.lines(1...30)
        let shown = Self.lines(1...30, replacing: [20: "twenty"])
        let hunk = try #require(try Self.hunks(head, shown).first)
        let current = "typed\n" + shown

        #expect(LeoHunkRevert.revert(hunk, base: head, head: head, shown: shown, current: current) == .applied("typed\n" + head))
    }
}
