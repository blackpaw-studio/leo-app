import Foundation
import Testing

@testable import LeoSyntax

@Suite("LeoHighlightSpans")
struct LeoHighlightSpansTests {
    private func span(_ location: Int, _ length: Int, _ token: LeoSyntaxToken = .keyword) -> LeoColourSpan {
        LeoColourSpan(range: NSRange(location: location, length: length), token: token)
    }

    private func spans(_ values: LeoColourSpan...) -> LeoHighlightSpans {
        var result = LeoHighlightSpans()
        result.replace(in: NSRange(location: 0, length: 1_000), with: values)
        return result
    }

    @Test("spans(in:) returns what overlaps the range, in order")
    func spansInRange() {
        let model = spans(span(0, 3), span(10, 4, .string), span(30, 2, .comment))
        #expect(model.spans(in: NSRange(location: 8, length: 10)) == [span(10, 4, .string)])
        #expect(model.spans(in: NSRange(location: 2, length: 30)).map(\.range.location) == [0, 10, 30])
        #expect(model.spans(in: NSRange(location: 4, length: 5)).isEmpty)
        #expect(model.spans(in: NSRange(location: 40, length: 0)).isEmpty)
    }

    @Test("replacing a range keeps the parts of spans outside it")
    func replaceClipsNeighbours() {
        var model = spans(span(0, 10, .comment))
        model.replace(in: NSRange(location: 4, length: 2), with: [span(4, 2, .string)])
        #expect(model.all == [span(0, 4, .comment), span(4, 2, .string), span(6, 4, .comment)])
    }

    @Test("replacing reports the extent that differs, and nothing when it is the same")
    func replaceReportsTheChange() {
        var model = spans(span(0, 3), span(10, 4, .string), span(30, 2, .comment))
        let same = model.replace(in: NSRange(location: 0, length: 100), with: [span(0, 3), span(10, 4, .string), span(30, 2, .comment)])
        #expect(same == nil)
        let changed = model.replace(in: NSRange(location: 0, length: 100), with: [span(0, 3), span(10, 4, .number), span(30, 2, .comment)])
        #expect(changed == NSRange(location: 10, length: 4))
    }

    @Test("an edit shifts the spans after it and drops the colour of what it replaced")
    func editShifts() {
        var model = spans(span(0, 3), span(10, 4, .string), span(30, 2, .comment))
        // Replace 2 characters at 10 with 5: the edited range is {10, 5}, delta +3.
        model.applyEdit(range: NSRange(location: 10, length: 5), delta: 3)
        #expect(model.all == [span(0, 3), span(15, 2, .string), span(33, 2, .comment)])
    }

    @Test("typing inside a coloured token keeps the token coloured")
    func insertionInsideASpanExtendsIt() {
        var model = spans(span(10, 6, .string))
        model.applyEdit(range: NSRange(location: 12, length: 1), delta: 1)
        #expect(model.all == [span(10, 7, .string)])
    }

    @Test("typing at the edge of a token does not extend it")
    func insertionAtAnEdgeDoesNot() {
        var model = spans(span(10, 6, .string))
        model.applyEdit(range: NSRange(location: 16, length: 1), delta: 1)
        #expect(model.all == [span(10, 6, .string)])
        model.applyEdit(range: NSRange(location: 10, length: 1), delta: 1)
        #expect(model.all == [span(11, 6, .string)])
    }

    @Test("deleting across a span trims it")
    func deletionTrims() {
        var model = spans(span(10, 10, .comment))
        // Delete {5, 8} (covering 5..<13) from the old text: the edited range is empty at 5, delta -8.
        model.applyEdit(range: NSRange(location: 5, length: 0), delta: -8)
        #expect(model.all == [span(5, 7, .comment)])
    }

    @Test("pruning keeps the spans that touch the window and drops the rest")
    func pruneKeepsOnlyTheWindow() {
        var spans = LeoHighlightSpans()
        spans.replace(in: NSRange(location: 0, length: 100), with: [
            LeoColourSpan(range: NSRange(location: 0, length: 10), token: .keyword),
            LeoColourSpan(range: NSRange(location: 40, length: 20), token: .string),
            LeoColourSpan(range: NSRange(location: 90, length: 10), token: .comment),
        ])

        spans.prune(keeping: NSRange(location: 50, length: 20))

        #expect(spans.all.map(\.token) == [.string])
    }

    @Test("pruning with several windows keeps the spans touching any of them")
    func pruneKeepsEveryWindow() {
        var spans = LeoHighlightSpans()
        spans.replace(in: NSRange(location: 0, length: 100), with: [
            LeoColourSpan(range: NSRange(location: 0, length: 10), token: .keyword),
            LeoColourSpan(range: NSRange(location: 40, length: 20), token: .string),
            LeoColourSpan(range: NSRange(location: 90, length: 10), token: .comment),
        ])

        spans.prune(keeping: [NSRange(location: 5, length: 10), NSRange(location: 85, length: 10)])

        #expect(spans.all.map(\.token) == [.keyword, .comment])
    }

    @Test("painting windows across a large document keeps the span count bounded")
    func windowsDoNotAccumulate() {
        var spans = LeoHighlightSpans()
        var peak = 0
        for window in 0..<200 {
            let range = NSRange(location: window * 1_000, length: 1_000)
            let painted = (0..<50).map { LeoColourSpan(range: NSRange(location: range.location + $0 * 20, length: 5), token: .keyword) }
            spans.replace(in: range, with: painted)
            spans.prune(keeping: range)
            peak = max(peak, spans.all.count)
        }
        #expect(peak <= 50)
    }
}
