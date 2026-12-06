import Foundation

/// Checks, made right before a Stage or Unstage, that the hunk the user clicked still describes
/// the repository. The view shows a hunk computed a moment ago; if the agent edited the file
/// since, its line numbers can point at other lines, and a patch narrowed to them would stage
/// lines the user never saw. Each check compares the shown hunk's lines with a fresh read.
public enum LeoHunkGuard {
    /// Whether every worktree line of a fresh index → worktree diff that falls in the shown
    /// hunk's new-side range is the line the shown hunk has at that number. Lines the fresh diff
    /// doesn't carry are unchanged against the index and won't be in the patch.
    public static func newSideMatches(_ shown: LeoHunk, indexToWorktree file: LeoFileDiff) -> Bool {
        let shownLines = numbered(shown.lines, \.newNumber)
        let range = shown.newStart..<(shown.newStart + shown.newCount)
        for hunk in file.hunks {
            for line in hunk.lines where line.kind == .added || line.kind == .context {
                guard let number = line.newNumber, range.contains(number) else { continue }
                if shownLines[number] != line.text { return false }
            }
        }
        return true
    }

    /// Whether the shown hunk's old-side lines (removed and context) are `text`'s lines at
    /// their numbers: the text the hunk's old side was computed from hasn't moved.
    public static func oldSideMatches(_ shown: LeoHunk, text: String) -> Bool {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if text.isEmpty || text.hasSuffix("\n") { lines.removeLast() }
        for line in shown.lines where line.kind == .removed || line.kind == .context {
            guard let number = line.oldNumber, lines.indices.contains(number - 1), lines[number - 1] == line.text else { return false }
        }
        return true
    }

    private static func numbered(_ lines: [LeoHunkLine], _ number: KeyPath<LeoHunkLine, Int?>) -> [Int: String] {
        var result: [Int: String] = [:]
        for line in lines where line.kind != .noNewlineMarker && line.kind != .removed {
            if let value = line[keyPath: number] { result[value] = line.text }
        }
        return result
    }
}
