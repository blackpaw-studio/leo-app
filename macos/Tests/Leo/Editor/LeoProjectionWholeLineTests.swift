import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Deleting whole lines next to an element (triple-click and Delete, Cut)
/// leaves it on its text, in the view that edits and in every other view: a
/// fold stays folded, a band stays on its lines, a gap stays above its line.
@MainActor
struct LeoProjectionWholeLineTests {
    private typealias Rig = LeoProjectionTestRig

    private static let fold = LeoTextProjection([.hidden(lines: 5..<50, placeholder: "Show 45 unchanged lines")])
    /// What the fold hides: lines 5 to 49, each with its line break.
    private static let folded = [(5..<50).map { "line \($0)\n" }.joined()]
    private static let tolerance: CGFloat = 0.5

    @Test func aWholeLineDeleteAboveAFoldKeepsItFoldedInBothViews() {
        let buffer = LeoEditorBuffer(text: Rig.numbered(100))
        let a = Rig(buffer)
        let b = Rig(buffer)
        defer { a.close(); b.close() }
        a.stack.apply(Self.fold)
        b.stack.apply(Self.fold)

        a.selectLine(4)
        a.textView.deleteBackward(nil)
        a.layOut()
        b.layOut()

        for rig in [a, b] {
            #expect(rig.hiddenText == Self.folded)
            #expect(rig.visibleFragments.map(\.line).prefix(6) == [0, 1, 2, 3, 4, 49])
            #expect(rig.fragment(ofLine: 4) is LeoPlaceholderFragment)
        }
    }

    @Test func aWholeLineDeleteAboveABandKeepsItInBothViews() {
        let buffer = LeoEditorBuffer(text: Rig.numbered(100))
        let a = Rig(buffer)
        let b = Rig(buffer)
        defer { a.close(); b.close() }
        let band = LeoLineStyles([(lines: 5..<8, style: .added)])
        a.stack.apply(.identity, lineStyles: band)
        b.stack.apply(.identity, lineStyles: band)

        a.selectLine(4)
        a.textView.deleteBackward(nil)
        a.layOut()
        b.layOut()

        for rig in [a, b] {
            #expect(rig.stack.lineStyles.runs.map(\.lines) == [4..<7])
            #expect((3...7).map { rig.fragment(ofLine: $0) is LeoLineBandFragment } == [false, true, true, true, false])
        }
    }

    @Test func aWholeLineDeleteAboveAGapKeepsItAboveItsLineInBothViews() throws {
        let buffer = LeoEditorBuffer(text: Rig.numbered(100))
        let a = Rig(buffer)
        let b = Rig(buffer)
        defer { a.close(); b.close() }
        let lineHeight = try #require(a.textTop(ofLine: 3)) - #require(a.textTop(ofLine: 2))
        let gap = LeoTextProjection([.gap(beforeLine: 5, height: 40, id: "comment")])
        a.stack.apply(gap)
        b.stack.apply(gap)

        a.selectLine(4)
        a.textView.deleteBackward(nil)
        a.layOut()
        b.layOut()

        for rig in [a, b] {
            #expect(rig.stack.projection.gaps.map(\.line) == [4])
            let tops = try (3...5).map { try #require(rig.textTop(ofLine: $0)) }
            #expect(abs(tops[1] - tops[0] - lineHeight - 40) <= Self.tolerance)
            #expect(abs(tops[2] - tops[1] - lineHeight) <= Self.tolerance)
        }
    }
}
