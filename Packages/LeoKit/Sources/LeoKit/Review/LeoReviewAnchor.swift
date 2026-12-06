import Foundation

/// Re-finds review comments after a diff refresh.
public enum LeoReviewAnchor {
    /// How far a line may move and still be found by its exact text.
    public static let searchRadius = 20
    public static let contextLines = 2

    public struct Snapshot: Sendable, Equatable {
        public let text: String
        public let before: [String]
        public let after: [String]
    }

    /// The text and ±2 context of `line` on `side`, from the lines the diff shows. Nil when the diff doesn't show it.
    public static func snapshot(line: Int, side: LeoReviewComment.Side, in diff: LeoFileDiff) -> Snapshot? {
        let lines = visibleLines(of: diff, side: side)
        guard let text = lines[line] else { return nil }
        let before = (1...contextLines).reversed().compactMap { lines[line - $0] }
        let after = (1...contextLines).compactMap { lines[line + $0] }
        return Snapshot(text: text, before: before, after: after)
    }

    /// The comment re-anchored in `diff`, or marked outdated (position unchanged) when it can't be found.
    public static func resolve(_ comment: LeoReviewComment, in diff: LeoFileDiff?) -> LeoReviewComment {
        var out = comment
        guard let diff, let line = locate(comment, in: visibleLines(of: diff, side: comment.side)) else {
            out.isOutdated = true
            return out
        }
        out.line = line
        out.isOutdated = false
        return out
    }

    private static func locate(_ comment: LeoReviewComment, in lines: [Int: String]) -> Int? {
        let matches = lines.filter { $0.value == comment.lineText }.map(\.key)
        let nearest = { (candidates: [Int]) in
            candidates.min { (abs($0 - comment.line), $0) < (abs($1 - comment.line), $1) }
        }
        let near = matches.filter { abs($0 - comment.line) <= searchRadius }
        let withContext = { (candidates: [Int]) in candidates.filter { contextMatches(comment, at: $0, in: lines) } }
        // Within the window a context match beats a nearer duplicate; outside it, context is required.
        return nearest(withContext(near)) ?? nearest(near) ?? nearest(withContext(matches))
    }

    /// Every stored context line that the diff still shows must match, and at least one must be shown.
    private static func contextMatches(_ comment: LeoReviewComment, at line: Int, in lines: [Int: String]) -> Bool {
        let expected = comment.contextBefore.enumerated().map { (line - comment.contextBefore.count + $0.offset, $0.element) }
            + comment.contextAfter.enumerated().map { (line + 1 + $0.offset, $0.element) }
        let shown = expected.compactMap { number, text in lines[number].map { $0 == text } }
        return !shown.isEmpty && !shown.contains(false)
    }

    private static func visibleLines(of diff: LeoFileDiff, side: LeoReviewComment.Side) -> [Int: String] {
        let pairs = diff.hunks.flatMap(\.lines).compactMap { line -> (Int, String)? in
            switch (side, line.kind) {
            case (.new, .context), (.new, .added): return line.newNumber.map { ($0, line.text) }
            case (.old, .context), (.old, .removed): return line.oldNumber.map { ($0, line.text) }
            default: return nil
            }
        }
        return Dictionary(pairs, uniquingKeysWith: { first, _ in first })
    }
}
