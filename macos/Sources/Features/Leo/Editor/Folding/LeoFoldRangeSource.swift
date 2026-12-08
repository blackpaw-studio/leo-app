import Foundation
import LeoKit
import LeoSyntax

/// Where a view's fold ranges come from: every block in the text as it is
/// now. Nil when nothing parses the text (no grammar, too big): no folds.
struct LeoFoldRangeSource {
    struct Result: Equatable {
        let ranges: [LeoFoldRange]
        /// An edit overtook the parse: the ranges are an older text's.
        let isStale: Bool
    }

    let query: @MainActor () async -> Result?
}

extension LeoFoldRangeSource {
    /// The tree-sitter parse of the buffer `stack` shows (whichever that is
    /// when asked), from its grammar's `folds.scm` or bracket nodes.
    static func highlighting(of stack: LeoEditorViewStack) -> Self {
        Self { [weak stack] in
            guard let highlighting = stack?.buffer?.highlighting, let result = await highlighting.foldResult() else { return nil }
            return Result(ranges: result.ranges.compactMap(LeoFoldRange.make(parsed:)), isStale: result.isStale)
        }
    }
}

extension LeoFoldRange {
    /// A parsed block as a fold. A block with no closing text is an
    /// indentation block (Python): its last line is body, so it folds with
    /// the rest and the line after it stands as the closing line.
    static func make(parsed block: LeoTreeSitterDocument.FoldRange) -> LeoFoldRange? {
        guard block.closingLineText.isEmpty else {
            return make(startLine: block.startLine, endLine: block.endLine, closingLineText: block.closingLineText)
        }
        let range = LeoFoldRange(startLine: block.startLine, endLine: block.endLine + 1, hidesClosingLine: false)
        return range.bodyLineCount >= 1 ? range : nil
    }
}
