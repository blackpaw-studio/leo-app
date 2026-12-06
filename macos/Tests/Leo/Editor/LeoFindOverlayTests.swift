import AppKit
import Testing

@testable import Ghostty

/// Find matches are an overlay the text view draws behind its text, so what
/// the draw path produces is what is checked. (That a change invalidates the
/// view is one `needsDisplay = true` in `findHighlights`' `didSet`: a view in
/// an offscreen test window is never clean, so it can't be observed here.)
@MainActor
struct LeoFindOverlayTests {
    /// Two words with a run of spaces between them: a match over the spaces
    /// has no glyph pixels in it, so its colour is the overlay's.
    private static let text = "aa    bb\n"
    private static let spaces = NSRange(location: 2, length: 4)

    private func hosted() -> (NSWindow, LeoEditorTextView) {
        let (scrollView, textView) = LeoEditorTextView.make()
        let size = NSSize(width: 500, height: 300)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        // ARC owns it: the default would release it again on close.
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        scrollView.frame = NSRect(origin: .zero, size: size)
        window.orderFrontRegardless()
        textView.load(Self.text, keepingSelection: false)
        scrollView.layoutSubtreeIfNeeded()
        textView.layoutSubtreeIfNeeded()
        return (window, textView)
    }

    /// The match's horizontal extent, in the text view's coordinates.
    private func columns(of range: NSRange, in textView: LeoEditorTextView) -> Range<CGFloat> {
        let character = ("a" as NSString).size(withAttributes: [.font: textView.theme.font]).width
        let left = textView.textContainerOrigin.x + (textView.textContainer?.lineFragmentPadding ?? 0) + CGFloat(range.location) * character
        return (left + character * 0.25)..<(left + CGFloat(range.length) * character - character * 0.25)
    }

    /// The strongest yellow in any pixel of the columns (any row, so the
    /// bitmap's orientation doesn't matter): yellow has little blue, and the
    /// editor's background and plain text are grey.
    private func yellowness(in columns: Range<CGFloat>, of textView: LeoEditorTextView) throws -> CGFloat {
        let rep = try #require(textView.bitmapImageRepForCachingDisplay(in: textView.bounds))
        textView.cacheDisplay(in: textView.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / textView.bounds.width
        var strongest: CGFloat = 0
        for x in Int(columns.lowerBound * scale)..<Int(columns.upperBound * scale) {
            for y in 0..<rep.pixelsHigh {
                guard let colour = rep.colorAt(x: x, y: y), colour.alphaComponent > 0,
                      let rgb = colour.usingColorSpace(.deviceRGB) else { continue }
                strongest = max(strongest, rgb.redComponent - rgb.blueComponent)
            }
        }
        return strongest
    }

    @Test func matchesAreDrawnBehindTheText() throws {
        let (window, textView) = hosted()
        defer { window.close() }
        let columns = columns(of: Self.spaces, in: textView)
        let before = try yellowness(in: columns, of: textView)

        textView.findHighlights = LeoFindHighlights(ranges: [Self.spaces], current: nil)
        let during = try yellowness(in: columns, of: textView)
        textView.findHighlights = LeoFindHighlights()
        let after = try yellowness(in: columns, of: textView)

        // A named tolerance: a grey background is not exactly equal in R and B.
        let greyTolerance: CGFloat = 0.03
        #expect(before < greyTolerance)
        #expect(during > 0.1)
        #expect(after < greyTolerance)
    }

    @Test func theCurrentMatchIsStrongerThanTheOthers() throws {
        let (window, textView) = hosted()
        defer { window.close() }
        let columns = columns(of: Self.spaces, in: textView)

        textView.findHighlights = LeoFindHighlights(ranges: [Self.spaces], current: nil)
        let other = try yellowness(in: columns, of: textView)
        textView.findHighlights = LeoFindHighlights(ranges: [Self.spaces], current: 0)
        let current = try yellowness(in: columns, of: textView)

        #expect(current > other)
    }

    @Test func onlyMatchesInViewAreDrawn() {
        var highlights = LeoFindHighlights(ranges: (0..<1000).map { NSRange(location: $0 * 10, length: 2) }, current: nil)
        #expect(highlights.indices(overlapping: NSRange(location: 5_000, length: 100)) == 500..<510)
        #expect(highlights.indices(overlapping: NSRange(location: 5_002, length: 8)).isEmpty)
        highlights.ranges = []
        #expect(highlights.indices(overlapping: NSRange(location: 0, length: 100)).isEmpty)
    }
}
