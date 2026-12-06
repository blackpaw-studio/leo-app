import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The row standing for a hidden range (the pill) is one line tall whatever
/// its first hidden line holds, and nothing drawn for hidden text (a find
/// match) lands on it.
@MainActor
struct LeoProjectionPillTests {
    private typealias Rig = LeoProjectionTestRig

    private static let fold = LeoTextProjection([.hidden(lines: 5..<50, placeholder: "Show 45 unchanged lines")])
    private static let tolerance: CGFloat = 0.5

    /// Lines `line 0` … `line 99`, with line 5 long enough to wrap many times.
    private static let text: String = {
        var lines = (0..<100).map { "line \($0)" }
        lines[5] = String(repeating: "wrapping words ", count: 300)
        return lines.joined(separator: "\n")
    }()

    @Test func aPillIsOneLineTallWhenItsFirstHiddenLineWraps() throws {
        let rig = Rig(LeoEditorBuffer(text: Self.text))
        defer { rig.close() }
        // Line 4 is a plain one-line row: the height a pill should have.
        let row = try #require(rig.fragment(ofLine: 4)).layoutFragmentFrame.height
        #expect(try #require(rig.fragment(ofLine: 5)).textLineFragments.count > 1)

        rig.stack.apply(Self.fold)
        rig.layOut()

        let pill = try #require(rig.fragment(ofLine: 5) as? LeoPlaceholderFragment)
        #expect(abs(pill.layoutFragmentFrame.height - row) <= Self.tolerance)
        // The row after it sits one line below it.
        let below = try #require(rig.fragment(ofLine: 50)).layoutFragmentFrame
        #expect(abs(below.minY - pill.layoutFragmentFrame.maxY) <= Self.tolerance)
    }

    @Test func findMatchesInHiddenTextDrawNothingOnThePill() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        rig.stack.apply(Self.fold)
        rig.layOut()
        let matches = [2, 5, 20].map { NSRange(location: rig.start(ofLine: $0), length: 4) }
        rig.textView.findHighlights = LeoFindHighlights(ranges: matches, current: 1)

        let boxes = rig.textView.findHighlightBoxes(in: rig.textView.visibleRect)

        let pill = try #require(rig.fragment(ofLine: 5)).layoutFragmentFrame
            .offsetBy(dx: rig.textView.textContainerOrigin.x, dy: rig.textView.textContainerOrigin.y)
        #expect(!boxes.isEmpty)
        #expect(boxes.allSatisfy { !$0.rect.intersects(pill) })
        // The visible match on line 2 still draws.
        let line2 = try #require(rig.textTop(ofLine: 2))
        #expect(boxes.contains { abs($0.rect.minY - line2) <= Self.tolerance && !$0.isCurrent })
    }
}
