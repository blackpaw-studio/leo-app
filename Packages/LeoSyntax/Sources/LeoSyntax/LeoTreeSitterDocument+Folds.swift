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
        let isIndentation: Bool

        init(language: LeoSyntaxLanguage, configuration: LanguageConfiguration) {
            self.language = configuration.language
            query = configuration.queries[.custom("folds")]
            isIndentation = language == .python
        }
    }

    /// The blocks that can fold and touch `lines` (every one when nil), outermost first, at most
    /// one per header line (the longest). Parsed from a text snapshot on a utility task once per
    /// buffer revision, so a viewport query after the first reuses the whole-document set. When an
    /// edit lands mid-parse it parses again, so the answer always belongs to the revision it returns at.
    public func foldRanges(in lines: Range<Int>? = nil) async -> [FoldRange] {
        let all = await currentFoldRanges()
        guard let lines else { return all }
        return all.filter { $0.startLine < lines.upperBound && $0.endLine >= lines.lowerBound }
    }

    private func currentFoldRanges() async -> [FoldRange] {
        while true {
            let asked = revision
            if let cachedFolds, cachedFolds.revision == asked { return cachedFolds.ranges }
            let task: Task<[FoldRange], Never>
            if let foldsInFlight, foldsInFlight.revision == asked {
                task = foldsInFlight.task
            } else {
                foldParseCount += 1
                let source = content()
                let foldSource = foldSource
                task = Task.detached(priority: .utility) { Self.foldRanges(in: source, using: foldSource) }
                foldsInFlight = (asked, task)
            }
            let ranges = await task.value
            guard asked == revision else { continue }
            cachedFolds = (asked, ranges)
            if foldsInFlight?.revision == asked { foldsInFlight = nil }
            return ranges
        }
    }

    private nonisolated static let bracketPairs = [("{", "}"), ("[", "]"), ("(", ")")]

    /// A named node whose first and last children are a matching bracket pair.
    private nonisolated static func bracketQueries(for language: Language) -> [Query] {
        bracketPairs.compactMap { open, close in
            try? Query(language: language, data: Data("(_ . \"\(open)\" \"\(close)\" .) @fold".utf8))
        }
    }

    private nonisolated static func foldRanges(in source: String, using fold: FoldSource) -> [FoldRange] {
        let parser = Parser()
        guard (try? parser.setLanguage(fold.language)) != nil, let tree = parser.parse(source) else { return [] }
        var queries: [(query: Query, isIndentation: Bool)] = []
        if let query = fold.query { queries.append((query, fold.isIndentation)) }
        // Grammars with no folds.scm fold on brackets; Python's blocks are indentation, so its
        // brackets (lists, calls, dicts) come on top of its query.
        if fold.query == nil || fold.isIndentation {
            queries += bracketQueries(for: fold.language).map { ($0, false) }
        }
        var longest: [Int: (end: Int, isIndentation: Bool)] = [:]
        for (query, isIndentation) in queries {
            for match in query.execute(in: tree) {
                for capture in match.captures where capture.name == "fold" {
                    let range = capture.node.pointRange
                    let start = Int(range.lowerBound.row)
                    // A node that swallows its trailing newline ends at column 0 of the next line.
                    let end = Int(range.upperBound.row) - (range.upperBound.column == 0 ? 1 : 0)
                    guard end > start, end > (longest[start]?.end ?? start) else { continue }
                    longest[start] = (end, isIndentation)
                }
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
