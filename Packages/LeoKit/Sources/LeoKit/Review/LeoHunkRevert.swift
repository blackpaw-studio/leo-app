import Foundation

/// Reverts one hunk a diff shows, in memory (spec, Revert): a committed hunk goes back to the
/// diff's base (merge-base → worktree), an uncommitted or mixed one in All changes only to HEAD
/// (HEAD → worktree), so committed work in the same hunk stays. In Uncommitted the diff's base
/// is HEAD, so the two agree.
public enum LeoHunkRevert {
    /// `current` with `hunk` undone. `hunk` is one of the diff between `base` and `shown`, the
    /// worktree text the diff was computed from (never the current text: an edit since then may
    /// have moved the hunk, and ``LeoPatchBuilder/revert(hunk:from:shownIn:in:)`` needs the text
    /// it was found in to tell a move from a lookalike). With `head`, only HEAD → `shown`'s changes
    /// inside the hunk's changed lines are undone; none there is `.noLongerApplies`.
    public static func revert(_ hunk: LeoHunk, base: String, head: String?, shown: String, current: String) -> LeoRevertResult {
        guard let head else { return LeoPatchBuilder.revert(hunk: hunk, from: base, shownIn: shown, in: current) }
        // No context: each change on its own, so one next to the hunk (but not in it) stays.
        guard case .hunks(let sinceHead)? = try? LeoHunkBuilder.hunks(old: head, new: shown, context: 0) else { return .noLongerApplies }
        let span = LeoPatchBuilder.changedRange(of: hunk, side: .new)
        let inside = sinceHead.filter { touches(LeoPatchBuilder.changedRange(of: $0, side: .new), span) }
        guard !inside.isEmpty else { return .noLongerApplies }
        // Bottom up, so each revert leaves the lines the ones above it match where they were.
        var text = current
        for change in inside.sorted(by: { $0.newStart > $1.newStart }) {
            guard case .applied(let reverted) = LeoPatchBuilder.revert(hunk: change, from: head, shownIn: shown, in: text) else {
                return .noLongerApplies
            }
            text = reverted
        }
        return .applied(text)
    }

    /// Whether two changed ranges (1-based, half-open; an empty one is the gap after its lower
    /// bound's line, a deletion) meet: lines in common, or a gap at either end of the other.
    private static func touches(_ lhs: Range<Int>, _ rhs: Range<Int>) -> Bool {
        switch (lhs.isEmpty, rhs.isEmpty) {
        case (false, false): lhs.overlaps(rhs)
        case (true, false): contains(gap: lhs.lowerBound, in: rhs)
        case (false, true): contains(gap: rhs.lowerBound, in: lhs)
        case (true, true): lhs.lowerBound == rhs.lowerBound
        }
    }

    /// A gap after line `gap` sits in `lines` when it is before, inside or right after them.
    private static func contains(gap: Int, in lines: Range<Int>) -> Bool {
        lines.lowerBound - 1 <= gap && gap <= lines.upperBound - 1
    }
}
