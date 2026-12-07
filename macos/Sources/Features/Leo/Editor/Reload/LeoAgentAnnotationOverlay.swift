import AppKit
import LeoKit

/// `✦ <agent> · 2m ago` (engine spec), drawn after the caret line's text
/// while that line is one the agent changed. A label over the text view:
/// nothing is added to the text or its layout.
@MainActor
final class LeoAgentAnnotationOverlay: NSTextField {
    /// Room between the line's text and the annotation.
    static let gap: CGFloat = 24

    /// The text on screen; nil while hidden.
    private(set) var shownText: String?

    convenience init() {
        self.init(labelWithString: "")
        font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        textColor = .systemPurple
        lineBreakMode = .byClipping
        isHidden = true
    }

    /// Clicks go to the text below.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func install(in textView: LeoEditorTextView) {
        font = .systemFont(ofSize: max(textView.theme.font.pointSize - 1, NSFont.smallSystemFontSize))
        textView.addSubview(self)
    }

    /// Shows `text` after the end of `line` (as laid out), or hides it: no
    /// text, or the line isn't laid out.
    func show(_ text: String?, afterLine line: Int, in textView: LeoEditorTextView) {
        guard let text, let end = Self.lineEnd(line, in: textView) else { return hide() }
        if stringValue != text {
            stringValue = text
            setAccessibilityLabel(text)
        }
        shownText = text
        let size = intrinsicContentSize
        let origin = NSPoint(x: end.x + Self.gap, y: (end.midY - size.height / 2).rounded())
        let frame = NSRect(origin: origin, size: size)
        if self.frame != frame { self.frame = frame }
        isHidden = false
    }

    /// Shows `text` at the start of `row` (in the text view), vertically
    /// centred in it: a note where a line has no text to follow.
    func show(_ text: String, inRow row: NSRect) {
        if stringValue != text {
            stringValue = text
            setAccessibilityLabel(text)
        }
        shownText = text
        let size = intrinsicContentSize
        let frame = NSRect(origin: NSPoint(x: row.minX + Self.gap, y: (row.midY - size.height / 2).rounded()), size: size)
        if self.frame != frame { self.frame = frame }
        isHidden = false
    }

    func hide() {
        shownText = nil
        isHidden = true
    }

    /// Where `line`'s text ends -- the x after its last glyph, and the
    /// middle of the row it ends on -- in the text view; nil when it isn't laid out.
    private static func lineEnd(_ line: Int, in textView: LeoEditorTextView) -> (x: CGFloat, midY: CGFloat)? {
        guard let index = textView.viewStack?.buffer?.lineIndex, let start = index.range(ofLine: line)?.lowerBound,
              let viewport = textView.viewportCharacterRange, NSLocationInRange(start, NSRange(location: viewport.location, length: viewport.length + 1)),
              let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let location = content.location(layoutManager.documentRange.location, offsetBy: start),
              let fragment = layoutManager.textLayoutFragment(for: location), let last = fragment.textLineFragments.last else { return nil }
        let origin = textView.textContainerOrigin
        let frame = fragment.layoutFragmentFrame
        let bounds = last.typographicBounds
        return (frame.minX + origin.x + bounds.maxX, frame.minY + origin.y + bounds.midY)
    }
}
