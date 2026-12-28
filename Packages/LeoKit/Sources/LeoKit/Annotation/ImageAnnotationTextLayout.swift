import CoreGraphics
import CoreText
import Foundation

/// Wrapped, outlined text in upright pixels. The font is made at pixel size,
/// so line breaks never depend on zoom.
struct ImageAnnotationTextLayout {
    /// The text's top-left, moved as needed to keep the outline in the image.
    let origin: CGPoint
    let size: CGSize
    let outlineWidth: CGFloat
    private let lines: [CTLine]
    private let ascent: CGFloat
    private let lineHeight: CGFloat

    /// The block including the outline around it.
    var outlinedFrame: CGRect {
        CGRect(origin: origin, size: size).insetBy(dx: -outlineWidth / 2, dy: -outlineWidth / 2)
    }

    init(_ text: String, at normalized: CGPoint, pixelSize: CGSize) {
        let metrics = ImageAnnotationMetrics(pixelSize: pixelSize)
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, metrics.fontSize, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, metrics.fontSize, nil)
        let lines = Self.wrap(text, font: font, width: metrics.textWrapWidth)
        let ascent = CTFontGetAscent(font)
        let lineHeight = ascent + CTFontGetDescent(font) + CTFontGetLeading(font)
        let widest = lines.map {
            CTLineGetTypographicBounds($0, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth($0)
        }.max() ?? 0
        let size = CGSize(width: widest, height: lineHeight * CGFloat(max(lines.count, 1)))
        let pad = metrics.outlineWidth / 2
        origin = CGPoint(
            x: max(pad, min(normalized.x * pixelSize.width, pixelSize.width - pad - size.width)),
            y: max(pad, min(normalized.y * pixelSize.height, pixelSize.height - pad - size.height))
        )
        self.size = size
        self.lines = lines
        self.ascent = ascent
        self.lineHeight = lineHeight
        outlineWidth = metrics.outlineWidth
    }

    /// Draws into a y-down context: every outline first, so no line's outline
    /// covers the line above.
    func draw(color: ImageAnnotationColor, in context: CGContext) {
        let matrix = context.textMatrix
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.setLineWidth(outlineWidth)
        context.setLineJoin(.round)
        context.setStrokeColor(color.outlineColor)
        context.setFillColor(color.cgColor)
        for mode in [CGTextDrawingMode.stroke, .fill] {
            context.setTextDrawingMode(mode)
            for (index, line) in lines.enumerated() {
                context.textPosition = CGPoint(x: origin.x, y: origin.y + ascent + CGFloat(index) * lineHeight)
                CTLineDraw(line, context)
            }
        }
        context.restoreGState()
        context.textMatrix = matrix
    }

    private static func wrap(_ text: String, font: CTFont, width: CGFloat) -> [CTLine] {
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ])
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        var lines: [CTLine] = []
        var start = 0
        while start < attributed.length {
            let count = max(CTTypesetterSuggestLineBreak(typesetter, start, Double(width)), 1)
            lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count)))
            start += count
        }
        return lines
    }
}
