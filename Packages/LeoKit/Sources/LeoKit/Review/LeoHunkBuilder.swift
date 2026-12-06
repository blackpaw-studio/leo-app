import Foundation

public enum LeoHunkBuildResult: Sendable, Equatable {
    case hunks([LeoHunk])
    /// The texts differ by more than the edit-distance cap; the caller shows no inline diff.
    case tooLarge
}

/// Builds `git diff -U<context>` hunks from two texts, so the diff view can recompute them
/// from the live buffer. Grouping, ranges and numbering follow git: changes at most
/// `2 * context` unchanged lines apart share a hunk, and a side with no lines in a hunk
/// reports the line before it as its start. `ignoringWhitespace` follows `git diff -w`.
public enum LeoHunkBuilder {
    public static let noNewlineMarker = "\\ No newline at end of file"

    public static func hunks(
        old: String,
        new: String,
        context: Int = 3,
        maxEditDistance: Int = LeoLineDiff.defaultMaxEditDistance,
        ignoringWhitespace: Bool = false
    ) throws -> LeoHunkBuildResult {
        guard let changes = try LeoLineDiff.hunkRanges(
            from: old, to: new, maxEditDistance: maxEditDistance, ignoringWhitespace: ignoringWhitespace)
        else {
            return .tooLarge
        }
        let context = max(0, context)
        let oldLines = LeoLineDiff.lines(of: old)
        let newLines = LeoLineDiff.lines(of: new)
        let groups = group(changes, context: context)
        return .hunks(groups.map { build($0, old: oldLines, new: newLines, context: context) })
    }

    private static func group(_ changes: [LeoDiffHunk], context: Int) -> [[LeoDiffHunk]] {
        var groups: [[LeoDiffHunk]] = []
        for change in changes {
            if let last = groups.last?.last, change.oldRange.lowerBound - last.oldRange.upperBound <= 2 * context {
                groups[groups.count - 1].append(change)
            } else {
                groups.append([change])
            }
        }
        return groups
    }

    private static func build(_ group: [LeoDiffHunk], old: [String], new: [String], context: Int) -> LeoHunk {
        let first = group[0]
        let last = group[group.count - 1]
        let lead = min(context, first.oldRange.lowerBound)
        let trail = min(context, old.count - last.oldRange.upperBound)
        let oldBegin = first.oldRange.lowerBound - lead
        let newBegin = first.newRange.lowerBound - lead

        var lines: [LeoHunkLine] = []
        var oldNumber = oldBegin + 1
        var newNumber = newBegin + 1
        func common(_ count: Int) {
            for _ in 0..<count {
                // The new side's text, as git -w prints a line that differs only in whitespace.
                append(.context, new[newNumber - 1], old: oldNumber, new: newNumber, to: &lines)
                oldNumber += 1
                newNumber += 1
            }
        }
        common(lead)
        for (index, change) in group.enumerated() {
            if index > 0 { common(change.oldRange.lowerBound - (oldNumber - 1)) }
            for line in change.oldRange {
                append(.removed, old[line], old: oldNumber, new: nil, to: &lines)
                oldNumber += 1
            }
            for line in change.newRange {
                append(.added, new[line], old: nil, new: newNumber, to: &lines)
                newNumber += 1
            }
        }
        common(trail)

        let oldCount = oldNumber - 1 - oldBegin
        let newCount = newNumber - 1 - newBegin
        return LeoHunk(
            oldStart: oldCount == 0 ? oldBegin : oldBegin + 1, oldCount: oldCount,
            newStart: newCount == 0 ? newBegin : newBegin + 1, newCount: newCount,
            symbol: "", lines: lines)
    }

    /// Appends the line without its `\n` (a `\r` stays), then git's marker if it had no newline.
    private static func append(
        _ kind: LeoHunkLine.Kind, _ raw: String, old: Int?, new: Int?, to lines: inout [LeoHunkLine]
    ) {
        let hasNewline = raw.utf8.last == UInt8(ascii: "\n")
        let text = hasNewline ? String(String.UnicodeScalarView(raw.unicodeScalars.dropLast())) : raw
        lines.append(LeoHunkLine(kind: kind, text: text, oldNumber: old, newNumber: new))
        if !hasNewline {
            lines.append(LeoHunkLine(kind: .noNewlineMarker, text: noNewlineMarker, oldNumber: nil, newNumber: nil))
        }
    }
}
