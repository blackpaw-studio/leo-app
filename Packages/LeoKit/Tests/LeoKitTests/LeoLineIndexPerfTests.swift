import Foundation
import Testing

@testable import LeoKit

/// A multi-cursor keystroke applies one line edit per caret to the buffer's line index
/// (`LeoEditorBuffer.performBatch`), so on a 5 MB file the index is rewritten 200 times per
/// keystroke. Release builds only (`LEO_PERF=1 swift test -c release --filter LeoLineIndexPerfTests`).
@Suite("LeoLineIndex perf", .enabled(if: ProcessInfo.processInfo.environment["LEO_PERF"] == "1"))
struct LeoLineIndexPerfTests {
    /// ~120k lines, the spec's 5 MB file.
    private static let lineCount = 120_000
    private static let caretCount = 200
    /// Why: the spec gives the whole keystroke (storage edit, fan-out, layout, display) 50 ms; the index
    /// is one stage of it, so it may take at most a fifth.
    private static let batchBudget = Duration.milliseconds(10)

    @Test("200 one-character edits, last to first, on a 120k-line index")
    func batchOfEditsIsWithinBudget() {
        let text = (0..<Self.lineCount).map { "let value\($0) = \($0)" }.joined(separator: "\n")
        var index = LeoLineIndex(text)
        let stride = Self.lineCount / Self.caretCount
        let offsets = (0..<Self.caretCount).map { index.range(ofLine: $0 * stride)!.lowerBound + 3 }

        let elapsed = ContinuousClock().measure {
            for offset in offsets.reversed() { index.apply(LeoLineEdit(range: offset..<offset, replacement: "x")) }
        }

        print("LEO_PERF line index, \(Self.caretCount) edits on \(Self.lineCount) lines: \(elapsed)")
        #expect(index.length == text.utf16.count + Self.caretCount)
        #expect(elapsed <= Self.batchBudget)
    }
}
