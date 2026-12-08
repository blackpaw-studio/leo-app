import Foundation
import Testing

@testable import LeoSyntax

/// Whole-document fold ranges on a ~5 MB, ~120k-line Swift file. Release builds on an idle host
/// only (`LEO_PERF=1 swift test -c release`); the budget is set at the M2 integration gate, so this
/// records the time and asserts only that folds came back.
@MainActor
@Suite("LeoTreeSitterDocument fold perf", .enabled(if: ProcessInfo.processInfo.environment["LEO_PERF"] == "1"))
struct LeoTreeSitterDocumentFoldPerfTests {
    private static let unit = """
    final class Widget%d {
        var items: [Int] = [
            1,
            2,
        ]

        func run(_ x: Int) -> Int {
            if x > 0 {
                return items.map { value in
                    value + x
                }.reduce(0, +)
            }
            return 0
        }
    }

    """

    @Test("whole-document fold ranges, off the main actor")
    func wholeDocumentFoldRanges() async throws {
        let source = (0..<8_000).map { String(format: Self.unit, $0) }.joined()
        let lineCount = source.split(separator: "\n", omittingEmptySubsequences: false).count
        let document = try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { source }, onInvalidate: { _ in }))
        let clock = ContinuousClock()
        var folds: [LeoTreeSitterDocument.FoldRange] = []
        let elapsed = await clock.measure { folds = await document.foldRanges(in: nil) }
        print("LEO_PERF foldRanges: \(source.utf8.count) bytes, \(lineCount) lines, \(folds.count) folds, \(elapsed)")
        #expect(folds.count > 8_000)
    }
}
