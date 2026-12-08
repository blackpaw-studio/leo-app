import Foundation
import SwiftTreeSitter

extension LeoTreeSitterDocument {
    /// A block that can fold: `startLine` is its header line, `endLine` the last line of its text
    /// (0-based). `closingLineText` is `endLine`'s text, trimmed, so the host can tell a line that
    /// is only a closing delimiter (`}`, `]),`) from one that holds code. It is empty for an
    /// indentation block (Python), whose last line is body text that folds away with the rest.
    /// The editor adapts this to its `LeoFoldRange` through `LeoFoldRange.make`.
    public struct FoldRange: Equatable, Sendable {
        public let startLine: Int
        public let endLine: Int
        public let closingLineText: String

        public init(startLine: Int, endLine: Int, closingLineText: String) {
            self.startLine = startLine
            self.endLine = endLine
            self.closingLineText = closingLineText
        }
    }

    /// What a fold parse needs: the grammar, its `folds.scm` when it has one, and whether that
    /// query describes indentation blocks.
    struct FoldSource: Sendable {
        let language: Language
        let query: Query?

        init(configuration: LanguageConfiguration) {
            language = configuration.language
            query = configuration.queries[.custom("folds")]
        }
    }

    /// Fold ranges and whether an edit has landed since they were computed.
    public struct FoldResult: Sendable {
        public let ranges: [FoldRange]
        /// True when the text has changed since `ranges` were computed. Ask again after the next pause.
        public let isStale: Bool
    }

    /// The blocks that can fold and touch `lines` (every one when nil), outermost first, at most
    /// one per header line (the longest). Never waits for more than one computation: when edits
    /// keep arriving it answers with the last ranges, stale (`foldResult(in:)` says which).
    public func foldRanges(in lines: Range<Int>? = nil) async -> [FoldRange] {
        await foldResult(in: lines).ranges
    }

    public func foldResult(in lines: Range<Int>? = nil) async -> FoldResult {
        await folds.ranges(in: lines)
    }

    nonisolated static func foldRanges(in source: String, using fold: FoldSource) -> [FoldRange] {
        let parser = Parser()
        guard (try? parser.setLanguage(fold.language)) != nil, let tree = parser.parse(source) else { return [] }
        guard let query = fold.query else { return [] }
        var longest: [Int: (end: Int, isIndentation: Bool)] = [:]
        for match in query.execute(in: tree) {
            for capture in match.captures {
                guard let name = capture.name, name == "fold" || name == "fold.indent" else { continue }
                let range = capture.node.pointRange
                let start = Int(range.lowerBound.row)
                // A node that swallows its trailing newline ends at column 0 of the next line.
                let end = Int(range.upperBound.row) - (range.upperBound.column == 0 ? 1 : 0)
                guard end > start, end > (longest[start]?.end ?? start) else { continue }
                longest[start] = (end, name == "fold.indent")
            }
        }
        guard !longest.isEmpty else { return [] }
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        return longest.keys.sorted().compactMap { start in
            guard let (end, isIndentation) = longest[start], end < lines.count else { return nil }
            let closing = isIndentation ? "" : lines[end].trimmingCharacters(in: .whitespacesAndNewlines)
            return FoldRange(startLine: start, endLine: end, closingLineText: closing)
        }
    }
}
