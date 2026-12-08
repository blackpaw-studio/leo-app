import AppKit

/// The replace preview's struck matches (plan decision 6, mockup 04), drawn over the text: a red
/// tint over each struck part with a line through it. TextKit 2 rendering attributes draw the
/// tint but not a strikethrough, and changing them does not repaint fragments already laid out;
/// this view does neither. It is framed to the visible rect and drawn again on every overlay pass
/// (layout and scroll), from the layout manager's segments over the viewport only, as the find
/// bar's matches are. It never edits the text, regenerates paragraphs or invalidates layout.
@MainActor
final class LeoStrikeOverlay: NSView {
    static let tint = NSColor.systemRed.withAlphaComponent(0.25)
    static let lineColor = NSColor.systemRed
    static let lineWidth: CGFloat = 1

    /// The struck ranges, sorted and within the text.
    var ranges: [NSRange] = [] {
        didSet { if ranges != oldValue { refresh() } }
    }

    private weak var textView: LeoEditorTextView?

    override var isFlipped: Bool { true }

    /// Clicks go to the text below.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Joins `textView`, over its text, following its layout and scrolling.
    func install(in textView: LeoEditorTextView) {
        self.textView = textView
        setAccessibilityElement(false)
        textView.addSubview(self)
        // The view owns its stack and this overlay: they go together.
        _ = textView.viewStack?.observeLayout { [weak self] in self?.refresh() }
        refresh()
    }

    /// Covers the visible text and draws again (ranges, layout or scroll changed).
    func refresh() {
        guard let textView else { return }
        let visible = ranges.isEmpty ? .zero : textView.visibleRect
        if frame != visible { frame = visible }
        isHidden = ranges.isEmpty
        needsDisplay = true
    }

    /// The struck parts in view (inside `rect`, if given), in the text view's coordinates.
    func boxes(in rect: NSRect? = nil) -> [LeoStrikeBox] {
        guard !ranges.isEmpty, let textView, let layoutManager = textView.textLayoutManager,
              let content = layoutManager.textContentManager, !layoutManager.documentRange.isEmpty else { return [] }
        // Before the first layout there is no viewport: the first ranges stand in.
        let viewport = textView.viewportCharacterRange ?? NSRange(location: 0, length: textView.textLength)
        let origin = textView.textContainerOrigin
        let document = layoutManager.documentRange.location
        var boxes: [LeoStrikeBox] = []
        for index in LeoFindHighlights.indices(of: ranges, overlapping: viewport) {
            // A part in hidden text draws nothing: its segments would land on the placeholder row.
            for part in textView.viewStack?.visibleParts(of: ranges[index]) ?? [ranges[index]] {
                guard let start = content.location(document, offsetBy: part.location),
                      let end = content.location(start, offsetBy: part.length),
                      let textRange = NSTextRange(location: start, end: end) else { continue }
                layoutManager.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
                    let box = frame.offsetBy(dx: origin.x, dy: origin.y)
                    if rect.map(box.intersects) ?? true { boxes.append(Self.box(part, box)) }
                    return true
                }
            }
        }
        return boxes
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let textView else { return }
        for box in boxes(in: convert(dirtyRect, to: textView)) {
            Self.tint.setFill()
            convert(box.rect, from: textView).fill()
            Self.lineColor.setFill()
            convert(box.line, from: textView).fill()
        }
    }

    /// The line runs through the middle of the segment, the box's full width.
    private static func box(_ range: NSRange, _ rect: NSRect) -> LeoStrikeBox {
        let line = NSRect(x: rect.minX, y: (rect.midY - lineWidth / 2).rounded(.down), width: rect.width, height: lineWidth)
        return LeoStrikeBox(range: range, rect: rect, line: line)
    }
}

/// One struck part in view: its range, its tinted box and the line through it, in the text
/// view's coordinates.
struct LeoStrikeBox: Equatable {
    let range: NSRange
    let rect: NSRect
    let line: NSRect
}
