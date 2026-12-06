import AppKit
import LeoKit

/// Hosts the view that fills one gap (a hunk header, a comment box): a
/// subview of the text view, framed over the gap's empty space. Only gaps
/// in the viewport are placed; the rest are hidden. It is no accessibility
/// element itself: its content is (the text view lists it as a child).
final class LeoGapOverlayView: NSView {
    let gapID: String
    let contentView: NSView

    init(gapID: String, content: NSView) {
        self.gapID = gapID
        contentView = content
        super.init(frame: .zero)
        setAccessibilityElement(false)
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
}

/// Places a view's gap overlays from its layout: each gap's rect is the
/// space above its line's text, stacked when several share a line.
@MainActor
struct LeoGapOverlayPlacement {
    let projection: LeoTextProjection
    let lineIndex: LeoLineIndex
    let layoutManager: NSTextLayoutManager
    let containerOrigin: CGPoint
    let width: CGFloat

    /// The frames, in text-view coordinates, of the gaps whose line is laid
    /// out in the viewport, by gap id.
    func frames() -> [String: NSRect] {
        guard let content = layoutManager.textContentManager,
              let viewport = layoutManager.textViewportLayoutController.viewportRange else { return [:] }
        let document = layoutManager.documentRange.location
        let first = lineIndex.line(at: content.offset(from: document, to: viewport.location))
        let last = lineIndex.line(at: content.offset(from: document, to: viewport.endLocation))
        var frames: [String: NSRect] = [:]
        // The line being placed, and the top of its next gap (nil: not shown).
        var current: (line: Int, top: CGFloat?)?
        for gap in projection.gaps(in: first..<(last + 2)) {
            if current?.line != gap.line {
                if let textTop = textTop(ofLine: gap.line, content: content, document: document) {
                    current = (gap.line, textTop - projection.gapHeight(beforeLine: gap.line))
                } else {
                    // Room after the last line opens under its row.
                    current = (gap.line, isPastText(gap.line) ? lastRowBottom(before: gap.line, content: content, document: document) : nil)
                }
            }
            guard let top = current?.top else { continue }
            frames[gap.id] = NSRect(x: 0, y: top, width: width, height: gap.height)
            current?.top = top + gap.height
        }
        return frames
    }

    /// Whether `line` has no text: the empty line after a final newline, or
    /// past the end (where a gap is room after the last line).
    private func isPastText(_ line: Int) -> Bool {
        guard line > 0 else { return false }
        guard let range = lineIndex.range(ofLine: line) else { return true }
        return range.isEmpty && line == lineIndex.lineCount - 1
    }

    /// The bottom of the row the last line before `line` shows on (its
    /// placeholder's, when it is hidden), if that row is laid out.
    private func lastRowBottom(before line: Int, content: NSTextContentManager, document: NSTextLocation) -> CGFloat? {
        var last = min(line, lineIndex.lineCount) - 1
        if let range = lineIndex.range(ofLine: last), range.isEmpty, last > 0 { last -= 1 }
        if case .hidden(let hidden) = projection.role(ofLine: last) { last = hidden.lines.lowerBound }
        guard last >= 0, let start = lineIndex.range(ofLine: last)?.lowerBound,
              let location = content.location(document, offsetBy: start),
              let fragment = layoutManager.textLayoutFragment(for: location),
              content.offset(from: document, to: fragment.rangeInElement.location) == start,
              let row = fragment.textLineFragments.first else { return nil }
        return fragment.layoutFragmentFrame.minY + row.typographicBounds.maxY + containerOrigin.y
    }

    /// The y of the line's text, if its fragment is laid out and shown.
    private func textTop(ofLine line: Int, content: NSTextContentManager, document: NSTextLocation) -> CGFloat? {
        if case .hidden = projection.role(ofLine: line) { return nil }
        guard let start = lineIndex.range(ofLine: line)?.lowerBound,
              let location = content.location(document, offsetBy: start),
              let fragment = layoutManager.textLayoutFragment(for: location),
              content.offset(from: document, to: fragment.rangeInElement.location) == start else { return nil }
        let inFragment = fragment.textLineFragments.first?.typographicBounds.minY ?? 0
        return fragment.layoutFragmentFrame.minY + inFragment + containerOrigin.y
    }
}
