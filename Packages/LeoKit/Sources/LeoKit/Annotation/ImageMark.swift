import CoreGraphics
import Foundation

/// The six mark colors, in the order the editors offer them.
public enum ImageAnnotationColor: CaseIterable, Equatable, Sendable {
    case red, yellow, green, blue, black, white

    public var cgColor: CGColor {
        switch self {
        case .red: Self.srgb(0xff3b30)
        case .yellow: Self.srgb(0xffcc00)
        case .green: Self.srgb(0x34c759)
        case .blue: Self.srgb(0x0a7aff)
        case .black: Self.srgb(0x000000)
        case .white: Self.srgb(0xffffff)
        }
    }

    /// The color drawn around text so it reads on any background.
    public var outlineColor: CGColor {
        switch self {
        case .yellow, .white: Self.srgb(0x000000)
        case .red, .green, .blue, .black: Self.srgb(0xffffff)
        }
    }

    private static func srgb(_ hex: Int) -> CGColor {
        CGColor(
            srgbRed: CGFloat(hex >> 16 & 0xff) / 255,
            green: CGFloat(hex >> 8 & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1
        )
    }
}

public enum ImageAnnotationTool: CaseIterable, Equatable, Sendable {
    case select, pen, arrow, box, text
}

/// One mark. Coordinates are 0...1 on each axis of the upright image, origin
/// top-left. A text mark's point is the top-left of its first line.
public struct ImageMark: Identifiable, Equatable, Sendable {
    public enum Shape: Equatable, Sendable {
        case pen([CGPoint])
        case arrow(from: CGPoint, to: CGPoint)
        case box(CGRect)
        case text(String, at: CGPoint)
    }

    public let id: UUID
    public let color: ImageAnnotationColor
    public let shape: Shape

    public init(id: UUID = UUID(), color: ImageAnnotationColor, shape: Shape) {
        self.id = id
        self.color = color
        self.shape = shape
    }

    func with(_ shape: Shape) -> ImageMark {
        ImageMark(id: id, color: color, shape: shape)
    }
}

extension CGPoint {
    var clampedToUnit: CGPoint {
        CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    }

    func offset(by vector: CGVector) -> CGPoint {
        CGPoint(x: x + vector.dx, y: y + vector.dy)
    }
}

extension CGRect {
    init(enclosing points: [CGPoint]) {
        let xs = points.map(\.x), ys = points.map(\.y)
        let minX = xs.min() ?? 0, minY = ys.min() ?? 0
        self.init(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
    }
}

extension ImageMark.Shape {
    /// The shape with every point inside the image and a box's size positive.
    var clampedToImage: Self {
        switch self {
        case .pen(let points):
            .pen(points.map(\.clampedToUnit))
        case .arrow(let from, let to):
            .arrow(from: from.clampedToUnit, to: to.clampedToUnit)
        case .box(let rect):
            .box(CGRect(enclosing: [
                CGPoint(x: rect.minX, y: rect.minY).clampedToUnit,
                CGPoint(x: rect.maxX, y: rect.maxY).clampedToUnit,
            ]))
        case .text(let string, let origin):
            .text(string, at: origin.clampedToUnit)
        }
    }

    /// The box around the points that define the shape.
    var extent: CGRect {
        switch self {
        case .pen(let points): CGRect(enclosing: points)
        case .arrow(let from, let to): CGRect(enclosing: [from, to])
        case .box(let rect): rect.standardized
        case .text(_, let origin): CGRect(origin: origin, size: .zero)
        }
    }

    func translated(by vector: CGVector) -> Self {
        switch self {
        case .pen(let points): .pen(points.map { $0.offset(by: vector) })
        case .arrow(let from, let to): .arrow(from: from.offset(by: vector), to: to.offset(by: vector))
        case .box(let rect): .box(rect.offsetBy(dx: vector.dx, dy: vector.dy))
        case .text(let string, let origin): .text(string, at: origin.offset(by: vector))
        }
    }
}
