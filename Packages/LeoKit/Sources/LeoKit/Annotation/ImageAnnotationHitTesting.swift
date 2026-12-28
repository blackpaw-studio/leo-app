import CoreGraphics
import Foundation

extension ImageAnnotationRenderer {
    /// The mark a tap picks. The topmost stroke or text wins; a box's inside
    /// counts only when no stroke does. `tolerance` is in image pixels.
    static func mark(at point: CGPoint, tolerance: CGFloat, in annotation: ImageAnnotation) -> UUID? {
        let size = annotation.pixelSize
        let target = CGPoint(x: point.x * size.width, y: point.y * size.height)
        let topmostFirst = annotation.marks.reversed()
        let onStroke = topmostFirst.first { mark in
            if case .text(let text, let origin) = mark.shape {
                return ImageAnnotationTextLayout(text, at: origin, pixelSize: size).outlinedFrame
                    .insetBy(dx: -tolerance, dy: -tolerance)
                    .contains(target)
            }
            let strokes = ImageAnnotationStrokes(mark.shape, pixelSize: size)
            return strokes.distance(to: target) <= strokes.width / 2 + tolerance
        }
        let inside = topmostFirst.first { mark in
            if case .box(let rect) = mark.shape { return rect.contains(point) }
            return false
        }
        return (onStroke ?? inside)?.id
    }
}
