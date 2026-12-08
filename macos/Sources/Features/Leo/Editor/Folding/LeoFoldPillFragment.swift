import AppKit
import LeoKit

/// How a fold reads on its header row: the pill's label (`··· 1 line`), the
/// closing text that folded away with the body (`}`), and the body's line
/// count (VoiceOver: "1 line folded").
struct LeoFoldPresentation: Equatable {
    var pill: String
    var closingText: String?
    var bodyLines: Int

    /// A range nobody describes: its label, every hidden line counted.
    static func plain(_ hidden: LeoTextProjection.HiddenRange) -> Self {
        Self(pill: hidden.placeholder, closingText: nil, bodyLines: hidden.lines.count)
    }

    /// "Unfold 12 lines": the pill as a button.
    var buttonLabel: String { bodyLines == 1 ? "Unfold 1 line" : "Unfold \(bodyLines) lines" }

    /// "12 lines folded": what the header row says after its text.
    var foldedLabel: String { bodyLines == 1 ? "1 line folded" : "\(bodyLines) lines folded" }
}

/// A fold's header row (an inline hidden range's host line): the header's
/// own text, then a pill standing for the hidden lines and the closing text
/// that folded with them, so `init(…) {` reads `init(…) { ··· 1 line }` on
/// one row (mockup 02). The hidden lines have no row at all. A click on the
/// pill opens the fold (`LeoEditorTextView+Mouse`).
final class LeoFoldPillFragment: NSTextLayoutFragment {
    /// Space between the header's text and the pill, and the pill and the closing text.
    static let gap: CGFloat = 5
    static let horizontalPadding: CGFloat = 5
    /// The pill's text is this much smaller than the editor's.
    static let labelScale: CGFloat = 0.85

    var hidden = LeoTextProjection.HiddenRange(lines: 0..<0, placeholder: "", presentation: .inline)
    var presentation = LeoFoldPresentation(pill: "", closingText: nil, bodyLines: 0)
    var style = LeoProjectionStyle(font: .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular))

    private var labelFont: NSFont {
        NSFont.systemFont(ofSize: (style.font.pointSize * Self.labelScale).rounded())
    }

    private var labelAttributes: [NSAttributedString.Key: Any] {
        [.font: labelFont, .foregroundColor: style.placeholderText]
    }

    private var closingAttributes: [NSAttributedString.Key: Any] {
        [.font: style.font, .foregroundColor: style.foldClosingText]
    }

    /// The header's last text line, and where its text ends on it, in the
    /// fragment's coordinates (nil before layout).
    private var textEnd: (x: CGFloat, line: CGRect)? {
        guard let line = textLineFragments.last else { return nil }
        let string = line.attributedString.string as NSString
        var end = NSMaxRange(line.characterRange)
        while end > line.characterRange.location, Self.isLineBreak(string.character(at: end - 1)) { end -= 1 }
        let bounds = line.typographicBounds
        return (bounds.minX + line.locationForCharacter(at: end).x, bounds)
    }

    private static func isLineBreak(_ unit: unichar) -> Bool {
        unit == 0x0A || unit == 0x0D || unit == 0x2028 || unit == 0x2029
    }

    /// The pill, in the fragment's coordinates: after the header's text,
    /// centred on its last line.
    var pillRect: CGRect {
        guard let (x, line) = textEnd else { return .zero }
        let size = (presentation.pill as NSString).size(withAttributes: labelAttributes)
        let height = min(line.height, ceil(size.height) + 2)
        return CGRect(
            x: x + Self.gap, y: line.midY - height / 2,
            width: ceil(size.width) + 2 * Self.horizontalPadding, height: height
        )
    }

    /// Where the closing text is drawn, in the fragment's coordinates.
    private var closingRect: CGRect {
        guard let closing = presentation.closingText, let (_, line) = textEnd else { return .zero }
        let size = (closing as NSString).size(withAttributes: closingAttributes)
        return CGRect(x: pillRect.maxX + Self.gap, y: line.minY, width: ceil(size.width), height: line.height)
    }

    override var renderingSurfaceBounds: CGRect {
        let pill = pillRect
        guard !pill.isEmpty else { return super.renderingSurfaceBounds }
        return super.renderingSurfaceBounds.union(pill).union(closingRect.isEmpty ? pill : closingRect)
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        super.draw(at: point, in: context)
        let pill = pillRect
        guard !pill.isEmpty else { return }
        let shape = pill.offsetBy(dx: point.x, dy: point.y)
        context.saveGState()
        context.setFillColor(style.placeholderFill.cgColor)
        context.addPath(CGPath(roundedRect: shape, cornerWidth: shape.height / 2, cornerHeight: shape.height / 2, transform: nil))
        context.fillPath()
        context.restoreGState()

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        let label = presentation.pill as NSString
        let labelSize = label.size(withAttributes: labelAttributes)
        label.draw(at: CGPoint(x: shape.minX + Self.horizontalPadding, y: shape.midY - labelSize.height / 2), withAttributes: labelAttributes)
        if let closing = presentation.closingText, let (_, line) = textEnd {
            let rect = closingRect.offsetBy(dx: point.x, dy: point.y)
            let baseline = line.minY + (textLineFragments.last?.glyphOrigin.y ?? 0)
            let font = style.font
            (closing as NSString).draw(
                at: CGPoint(x: rect.minX, y: point.y + baseline - font.ascender), withAttributes: closingAttributes
            )
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
