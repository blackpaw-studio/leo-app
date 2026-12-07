import Foundation
import Testing
import LeoKit

@Suite("LeoLineAnnotations")
struct LeoLineAnnotationsTests {
    private let text = "l0\nl1\nl2\nl3\nl4\nl5\n"
    private let stamp = Date(timeIntervalSince1970: 1_000)

    private func annotated(_ lines: Range<Int>) -> LeoLineAnnotations {
        LeoLineAnnotations(ranges: [.init(lines: lines, agent: "alfred", timestamp: stamp)])
    }

    private func edit(_ range: Range<Int>, _ replacement: String) -> LeoLineEdit {
        LeoLineEdit(range: range, replacement: replacement)
    }

    @Test func shiftsOnEditAbove() {
        // Insert two whole lines at the start of l0.
        let result = annotated(2..<4).applying(edit(0..<0, "x\ny\n"), in: LeoLineIndex(text))
        #expect(result.ranges.map(\.lines) == [4..<6])
        #expect(result.ranges.first?.agent == "alfred")
        #expect(result.ranges.first?.timestamp == stamp)
    }

    @Test func dropsOnEditInside() {
        // Type a character inside l2 (offset 7 = "l2" start+1).
        let result = annotated(2..<4).applying(edit(7..<7, "z"), in: LeoLineIndex(text))
        #expect(result.ranges.isEmpty)
    }

    @Test func keepsOnEditBelow() {
        // Type inside l5.
        let result = annotated(1..<3).applying(edit(16..<16, "z"), in: LeoLineIndex(text))
        #expect(result.ranges.map(\.lines) == [1..<3])
    }

    @Test func deleteSpanningRangeDrops() {
        // Delete l1 through l4 whole lines.
        let result = annotated(2..<4).applying(edit(3..<15, ""), in: LeoLineIndex(text))
        #expect(result.ranges.isEmpty)
    }

    @Test func insertAtRangeStartShifts() {
        // Whole lines inserted at the start of l2, the range's first line.
        let result = annotated(2..<4).applying(edit(6..<6, "x\n"), in: LeoLineIndex(text))
        #expect(result.ranges.map(\.lines) == [3..<5])
    }

    @Test func insertAtRangeEndKeeps() {
        // Whole lines inserted at the start of l4, just past the range.
        let result = annotated(2..<4).applying(edit(12..<12, "x\n"), in: LeoLineIndex(text))
        #expect(result.ranges.map(\.lines) == [2..<4])
    }
}
