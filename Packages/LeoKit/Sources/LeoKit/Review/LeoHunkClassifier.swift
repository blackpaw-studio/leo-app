import Foundation

/// Where a hunk of the All changes diff (merge-base → worktree) came from.
public enum LeoHunkOrigin: Sendable, Equatable {
    /// HEAD already has the hunk's lines.
    case committed
    /// HEAD still has the merge-base's lines there.
    case uncommitted
    /// Neither: a committed edit that was edited again. Shown as Uncommitted.
    case mixed
}

/// How much of an Uncommitted hunk (HEAD → worktree) is in the index.
public enum LeoHunkStageState: Sendable, Equatable {
    case staged
    case unstaged
    case partly
}

/// Classifies a hunk by comparing three versions of the file over the hunk's range.
///
/// Both questions the review asks have the same shape: given a base text, a tip text and a
/// middle text between them, is the middle already the tip over the hunk, still the base,
/// or neither? Origin asks it of (merge-base, HEAD, worktree), stage state of (HEAD, index,
/// worktree). Ranges are mapped through `LeoLineDiff`, so edits elsewhere in the file that
/// shift line numbers do not matter.
public enum LeoHunkClassifier {
    public enum Relation: Sendable, Equatable {
        /// The middle equals the tip over the range.
        case tipEqual
        /// The middle equals the base over the (mapped) range.
        case baseEqual
        case mixed
    }

    // MARK: Adapters

    /// The origin of a merge-base → worktree hunk. A diff too large to compare is `.mixed`.
    public static func origin(
        hunk: LeoHunk, mergeBase: String, head: String, worktree: String
    ) throws -> LeoHunkOrigin {
        switch try relation(base: mergeBase, middle: head, tip: worktree, span: changedSpan(of: hunk)) {
        case .tipEqual: .committed
        case .baseEqual: .uncommitted
        case .mixed: .mixed
        }
    }

    /// The stage state of a HEAD → worktree hunk. A diff too large to compare is `.partly`.
    public static func stageState(
        hunk: LeoHunk, head: String, index: String, worktree: String
    ) throws -> LeoHunkStageState {
        switch try relation(base: head, middle: index, tip: worktree, span: changedSpan(of: hunk)) {
        case .tipEqual: .staged
        case .baseEqual: .unstaged
        case .mixed: .partly
        }
    }

    /// The 1-based HEAD lines a committed hunk's worktree lines come from, for
    /// `LeoGitWorkspace.newestCommit(path:lines:)`. Nil when the hunk removed lines without
    /// adding any (nothing to blame), or when HEAD and the worktree differ too much to map.
    public static func headRange(of hunk: LeoHunk, head: String, worktree: String) throws -> ClosedRange<Int>? {
        guard let runs = try LeoLineDiff.hunkRanges(from: head, to: worktree) else { return nil }
        let mapped = mapped(changedSpan(of: hunk).range, through: runs)
        return mapped.isEmpty ? nil : (mapped.lowerBound + 1)...mapped.upperBound
    }

    // MARK: Core

    /// The lines a hunk changed on its new side, with whether removals sit at its edges.
    public struct ChangedSpan: Sendable, Equatable {
        /// 0-based lines of the new side, from the hunk's first changed line to its last. A pure
        /// deletion is an empty range at the point the lines were removed from.
        public let range: Range<Int>
        /// The first group of changed lines removes lines, so a deletion right at the range's
        /// start belongs to the hunk.
        public let removalAtLowerEdge: Bool
        /// The same for the last group and the range's end.
        public let removalAtUpperEdge: Bool

        public init(range: Range<Int>, removalAtLowerEdge: Bool, removalAtUpperEdge: Bool) {
            self.range = range
            self.removalAtLowerEdge = removalAtLowerEdge
            self.removalAtUpperEdge = removalAtUpperEdge
        }
    }

    /// Compares `middle` with `tip` over `span` (lines of `tip`), then with `base` over the
    /// corresponding lines of `middle`. A diff past the edit-distance cap is `.mixed`.
    public static func relation(
        base: String, middle: String, tip: String, span: ChangedSpan
    ) throws -> Relation {
        guard let tipRuns = try LeoLineDiff.hunkRanges(from: middle, to: tip) else { return .mixed }
        if !tipRuns.contains(where: { touches($0.newRange, span) }) { return .tipEqual }
        guard let baseRuns = try LeoLineDiff.hunkRanges(from: base, to: middle) else { return .mixed }
        let middleSpan = ChangedSpan(
            range: mapped(span.range, through: tipRuns),
            removalAtLowerEdge: span.removalAtLowerEdge, removalAtUpperEdge: span.removalAtUpperEdge)
        return baseRuns.contains(where: { touches($0.newRange, middleSpan) }) ? .mixed : .baseEqual
    }

    /// The lines of the hunk's new side that it changed, from its first to its last changed
    /// line; context before and after is left out.
    public static func changedSpan(of hunk: LeoHunk) -> ChangedSpan {
        var cursor = hunk.newCount == 0 ? hunk.newStart : hunk.newStart - 1
        var first: Int?
        var end = cursor
        var groupRemoves: [Bool] = []
        var inGroup = false
        for line in hunk.lines {
            switch line.kind {
            case .context:
                cursor += 1
                inGroup = false
            case .added:
                first = first ?? cursor
                cursor += 1
                end = cursor
                if !inGroup { groupRemoves.append(false) }
                inGroup = true
            case .removed:
                first = first ?? cursor
                end = cursor
                if !inGroup { groupRemoves.append(false) }
                groupRemoves[groupRemoves.count - 1] = true
                inGroup = true
            case .noNewlineMarker:
                break
            }
        }
        let start = first ?? cursor
        return ChangedSpan(
            range: start..<max(start, end),
            removalAtLowerEdge: groupRemoves.first ?? false,
            removalAtUpperEdge: groupRemoves.last ?? false)
    }

    // MARK: Ranges

    /// Whether a differing run (as a range on one side) bears on `range` on that side.
    /// Runs that only abut the range do not, except an empty run (a deletion) at an edge whose
    /// changed group removes lines: that deletion is part of the hunk.
    private static func touches(_ run: Range<Int>, _ span: ChangedSpan) -> Bool {
        let range = span.range
        switch (run.isEmpty, range.isEmpty) {
        case (false, false): return run.overlaps(range)
        case (true, false):
            let at = run.lowerBound
            return (range.lowerBound < at && at < range.upperBound)
                || (at == range.lowerBound && span.removalAtLowerEdge)
                || (at == range.upperBound && span.removalAtUpperEdge)
        case (false, true): return run.lowerBound < range.lowerBound && range.lowerBound < run.upperBound
        case (true, true): return run.lowerBound == range.lowerBound
        }
    }

    /// The range of the old side that `range` (on the new side) came from. A run the range
    /// cuts through maps whole; an empty range also takes in lines removed exactly at its point.
    private static func mapped(_ range: Range<Int>, through runs: [LeoDiffHunk]) -> Range<Int> {
        let lower: Int
        let upper: Int
        if range.isEmpty {
            // Take in removed lines at the point: lower excludes them, upper includes them.
            lower = mapUpperEdge(range.lowerBound, runs)
            upper = mapLowerEdge(range.lowerBound, runs)
        } else {
            lower = mapLowerEdge(range.lowerBound, runs)
            upper = mapUpperEdge(range.upperBound, runs)
        }
        return min(lower, upper)..<max(lower, upper)
    }

    /// Maps a range's start. Runs ending at or before it, even empty ones at it, are behind it.
    private static func mapLowerEdge(_ line: Int, _ runs: [LeoDiffHunk]) -> Int {
        var shift = 0
        for run in runs {
            if run.newRange.upperBound <= line {
                shift += run.oldRange.count - run.newRange.count
            } else if run.newRange.lowerBound < line {
                return run.oldRange.lowerBound
            } else {
                break
            }
        }
        return line + shift
    }

    /// Maps a range's end. Runs that end at or before it are inside it, except an empty run
    /// at it, which is past it.
    private static func mapUpperEdge(_ line: Int, _ runs: [LeoDiffHunk]) -> Int {
        var shift = 0
        for run in runs {
            let atEdge = run.newRange.isEmpty && run.newRange.lowerBound == line
            if run.newRange.upperBound <= line, !atEdge {
                shift += run.oldRange.count - run.newRange.count
            } else if run.newRange.lowerBound < line {
                return run.oldRange.upperBound
            } else {
                break
            }
        }
        return line + shift
    }
}
