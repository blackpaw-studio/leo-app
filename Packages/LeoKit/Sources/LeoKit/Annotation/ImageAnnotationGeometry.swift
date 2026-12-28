import CoreGraphics
import Foundation

/// The stroked lines of a mark in upright pixels, shared by drawing, bounds
/// and hit-testing so they can't disagree.
struct ImageAnnotationStrokes {
    let polylines: [[CGPoint]]
    let width: CGFloat

    private static let headLengthPerWidth: CGFloat = 4.2
    /// Keeps a short arrow's head from swallowing its shaft.
    private static let headShareOfShortArrow: CGFloat = 0.7
    private static let headAngle: CGFloat = 0.55

    /// Text has no strokes.
    init(_ shape: ImageMark.Shape, pixelSize: CGSize) {
        let metrics = ImageAnnotationMetrics(pixelSize: pixelSize)
        func pixels(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * pixelSize.width, y: point.y * pixelSize.height)
        }
        switch shape {
        case .pen(let points):
            polylines = [points.map(pixels)]
            width = metrics.penWidth
        case .arrow(let from, let to):
            let tail = pixels(from), tip = pixels(to)
            polylines = [[tail, tip], Self.head(from: tail, to: tip, width: metrics.arrowWidth)]
            width = metrics.arrowWidth
        case .box(let rect):
            let low = pixels(CGPoint(x: rect.minX, y: rect.minY)), high = pixels(CGPoint(x: rect.maxX, y: rect.maxY))
            polylines = [[low, CGPoint(x: high.x, y: low.y), high, CGPoint(x: low.x, y: high.y), low]]
            width = metrics.boxWidth
        case .text:
            polylines = []
            width = 0
        }
    }

    private static func head(from tail: CGPoint, to tip: CGPoint, width: CGFloat) -> [CGPoint] {
        let angle = atan2(tip.y - tail.y, tip.x - tail.x)
        let length = min(width * headLengthPerWidth, hypot(tip.x - tail.x, tip.y - tail.y) * headShareOfShortArrow)
        func wing(_ turn: CGFloat) -> CGPoint {
            CGPoint(x: tip.x - length * cos(angle + turn), y: tip.y - length * sin(angle + turn))
        }
        return [wing(headAngle), tip, wing(-headAngle)]
    }

    var bounds: CGRect {
        CGRect(enclosing: polylines.flatMap { $0 }).insetBy(dx: -width / 2, dy: -width / 2)
    }

    /// The distance from a point to the nearest line, in pixels.
    func distance(to point: CGPoint) -> CGFloat {
        polylines.flatMap { line in
            zip(line, line.dropFirst()).map { Self.distance(from: point, toSegment: $0, $1) }
        }.min() ?? .infinity
    }

    private static func distance(from point: CGPoint, toSegment start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x, dy = end.y - start.y
        let squared = dx * dx + dy * dy
        let along = squared > 0 ? min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / squared, 0), 1) : 0
        return hypot(point.x - start.x - along * dx, point.y - start.y - along * dy)
    }
}
