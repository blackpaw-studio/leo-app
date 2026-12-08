import AppKit
import LeoKit

/// How a view draws its projection: the placeholder row and line bands.
struct LeoProjectionStyle {
    var font: NSFont
    var placeholderText: NSColor = .secondaryLabelColor
    var placeholderFill: NSColor = .quaternaryLabelColor.withAlphaComponent(0.35)
    /// The closing text a fold's header row draws after its pill (`}`).
    var foldClosingText: NSColor = .textColor
    var addedFill: NSColor = .systemGreen.withAlphaComponent(0.14)
    var removedFill: NSColor = .systemRed.withAlphaComponent(0.14)

    func fill(for style: LeoLineStyle) -> NSColor {
        switch style {
        case .added: addedFill
        case .removed: removedFill
        }
    }
}

extension NSTextLayoutFragment {
    /// The bottom of the fragment's own lines, in its coordinates. After a
    /// final newline TextKit 2 lays the empty line it opens out inside the
    /// last paragraph's fragment; that line belongs to no paragraph, so it
    /// is left out.
    var linesBottom: CGFloat {
        let lines = textLineFragments
        guard lines.count > 1, let last = lines.last, last.characterRange.length == 0 else { return layoutFragmentFrame.height }
        return last.typographicBounds.minY
    }
}

/// A fragment that paints the full width of its text container behind its
/// text, below any gap above it (the gap belongs to an overlay).
class LeoFullWidthFragment: NSTextLayoutFragment {
    /// A container that doesn't wrap is effectively infinite; a band is drawn
    /// this wide at most.
    static let maxBandWidth: CGFloat = 100_000

    /// The band in the fragment's own coordinates: from the first text line's
    /// top to the last line's bottom, across the container.
    var bandRect: CGRect {
        let frame = layoutFragmentFrame
        let textTop = textLineFragments.first?.typographicBounds.minY ?? 0
        let containerWidth = min(textLayoutManager?.textContainer?.size.width ?? frame.width, Self.maxBandWidth)
        return CGRect(x: -frame.minX, y: textTop, width: max(containerWidth, frame.width), height: linesBottom - textTop)
    }

    override var renderingSurfaceBounds: CGRect {
        super.renderingSurfaceBounds.union(bandRect)
    }

    func fillBand(_ color: NSColor, at point: CGPoint, in context: CGContext) {
        context.saveGState()
        context.setFillColor(color.cgColor)
        context.fill(bandRect.offsetBy(dx: point.x, dy: point.y))
        context.restoreGState()
    }
}

/// A whole-line background behind a styled line (a diff's added or removed
/// lines), then the text as usual.
final class LeoLineBandFragment: LeoFullWidthFragment {
    var style: LeoLineStyle = .added
    var fill: NSColor = .clear

    override func draw(at point: CGPoint, in context: CGContext) {
        fillBand(fill, at: point, in: context)
        super.draw(at: point, in: context)
    }
}

/// The row a hidden range shows as. Its text is the first hidden line's real
/// text (the same length, so offsets on either side map), never drawn: the
/// label is drawn in its place.
final class LeoPlaceholderFragment: LeoFullWidthFragment {
    var label = ""
    var style = LeoProjectionStyle(font: .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular))

    override func draw(at point: CGPoint, in context: CGContext) {
        fillBand(style.placeholderFill, at: point, in: context)
        let attributes: [NSAttributedString.Key: Any] = [.font: style.font, .foregroundColor: style.placeholderText]
        let text = label as NSString
        let size = text.size(withAttributes: attributes)
        let band = bandRect
        let lineOrigin = textLineFragments.first?.typographicBounds.origin ?? .zero
        let origin = CGPoint(x: point.x + lineOrigin.x, y: point.y + band.minY + (band.height - size.height) / 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        text.draw(at: origin, withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
    }
}
