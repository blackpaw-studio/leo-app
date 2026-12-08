import Foundation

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
}
