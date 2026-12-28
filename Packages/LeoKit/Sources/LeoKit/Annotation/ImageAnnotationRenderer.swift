import CoreGraphics

/// Draws marks, both for the on-screen overlay and for the export. Every
/// context must be y-down (a flipped `NSView`, or a `UIView`).
public enum ImageAnnotationRenderer {
    /// Draws into a context whose units are upright image pixels.
    public static func draw(_ marks: [ImageMark], pixelSize: CGSize, in context: CGContext) {
        for mark in marks {
            if case .text(let text, let origin) = mark.shape {
                ImageAnnotationTextLayout(text, at: origin, pixelSize: pixelSize).draw(color: mark.color, in: context)
            } else {
                stroke(ImageAnnotationStrokes(mark.shape, pixelSize: pixelSize), color: mark.color, in: context)
            }
        }
    }

    /// Draws over an image shown at `viewport.imageRect`, clipped to it.
    public static func draw(_ marks: [ImageMark], viewport: ImageAnnotationViewport, in context: CGContext) {
        let rect = viewport.imageRect
        let size = viewport.pixelSize
        guard size.width > 0, size.height > 0, rect.width > 0, rect.height > 0 else { return }
        context.saveGState()
        context.clip(to: rect)
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / size.width, y: rect.height / size.height)
        draw(marks, pixelSize: size, in: context)
        context.restoreGState()
    }

    /// What the mark covers, image-normalized. For text this is the block the
    /// text view should sit in, plus half the outline width on every side.
    public static func bounds(of mark: ImageMark, pixelSize: CGSize) -> CGRect {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return .zero }
        let pixels = if case .text(let text, let origin) = mark.shape {
            ImageAnnotationTextLayout(text, at: origin, pixelSize: pixelSize).outlinedFrame
        } else {
            ImageAnnotationStrokes(mark.shape, pixelSize: pixelSize).bounds
        }
        return pixels.applying(CGAffineTransform(scaleX: 1 / pixelSize.width, y: 1 / pixelSize.height))
    }

    /// The bold system font size, in image pixels.
    public static func fontSize(for pixelSize: CGSize) -> CGFloat {
        ImageAnnotationMetrics(pixelSize: pixelSize).fontSize
    }

    /// The width text wraps at, in image pixels.
    public static func textWrapWidth(for pixelSize: CGSize) -> CGFloat {
        ImageAnnotationMetrics(pixelSize: pixelSize).textWrapWidth
    }

    private static func stroke(_ strokes: ImageAnnotationStrokes, color: ImageAnnotationColor, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(strokes.width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for line in strokes.polylines {
            context.addLines(between: line)
        }
        context.strokePath()
        context.restoreGState()
    }
}
