import Foundation
import Testing

@testable import LeoSyntax

/// Fold ranges on a ~5 MB, ~120k-line Swift file shaped like the editor plan's step 0 generator
/// (nested types, methods and closures). Release builds on an idle host only
/// (`LEO_PERF=1 swift test -c release`); the budget is set at the M2 integration gate, so this
/// records the times and asserts only that folds came back.
@MainActor
@Suite("LeoTreeSitterDocument fold perf", .enabled(if: ProcessInfo.processInfo.environment["LEO_PERF"] == "1"))
struct LeoTreeSitterDocumentFoldPerfTests {
    private static let unitLines = 21
    private static let targetBytes = 5_000_000
    private static let targetLines = 120_000

    private static func unit(_ number: Int, comment: String) -> String {
        """
        // \(comment)
        final class Widget\(number) {
            var items: [Int] = [
                1,
                2,
            ]

            struct Inner {
                var value = 0
            }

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
    }

    private static func source() -> String {
        let units = targetLines / unitLines
        let bare = unit(0, comment: "").utf8.count
        let comment = String(repeating: "fixture ", count: max(0, (targetBytes / units - bare) / 8))
        return (0..<units).map { unit($0, comment: comment) }.joined()
    }

    @Test("viewport and whole-document fold ranges, off the main actor")
    func foldRangeTimes() async throws {
        let box = Box(Self.source())
        let lineCount = box.text.utf8.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
        let document = try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { box.text }, onInvalidate: { _ in }))
        let clock = ContinuousClock()
        var whole: [LeoTreeSitterDocument.FoldRange] = []

        let coldWhole = await clock.measure { whole = await document.foldRanges(in: nil) }
        let warmViewport = await clock.measure { _ = await document.foldRanges(in: 60_000..<60_050) }

        let edit = NSRange(location: (box.text as NSString).range(of: "Widget2000 ").location, length: 0)
        document.willChange(in: edit)
        box.text = (box.text as NSString).replacingCharacters(in: edit, with: "x")
        document.didChange(in: edit, delta: 1)

        let viewportAfterEdit = await clock.measure { _ = await document.foldRanges(in: 60_000..<60_050) }
        let wholeAfterEdit = await clock.measure { _ = await document.foldRanges(in: nil) }
        let viewportAfterWhole = await clock.measure { _ = await document.foldRanges(in: 60_000..<60_050) }

        print("LEO_PERF folds: \(box.text.utf8.count) bytes, \(lineCount) lines, \(whole.count) folds")
        print("LEO_PERF whole (cold, incl. initial parse): \(coldWhole)")
        print("LEO_PERF viewport (50 lines, whole cached): \(warmViewport)")
        print("LEO_PERF viewport after a 1-char edit (line index + query): \(viewportAfterEdit)")
        print("LEO_PERF whole after a 1-char edit (incremental tree): \(wholeAfterEdit)")
        print("LEO_PERF viewport once the whole set is fresh: \(viewportAfterWhole)")
        #expect(whole.count > 20_000)
    }

    private final class Box {
        var text: String
        init(_ text: String) { self.text = text }
    }
}
