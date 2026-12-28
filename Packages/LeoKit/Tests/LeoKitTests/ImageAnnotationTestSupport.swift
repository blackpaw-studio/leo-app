import CoreGraphics
import Foundation

@testable import LeoKit

/// A transparent bitmap with a y-down context, as the renderer expects.
struct AnnotationCanvas {
    enum Failure: Error { case noContext }

    let context: CGContext
    private let width: Int
    private let height: Int

    init(width: Int, height: Int) throws {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw Failure.noContext }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        self.context = context
        self.width = width
        self.height = height
    }

    /// `point` is in the y-down coordinates drawn into; row 0 is the top.
    func isPainted(_ point: CGPoint) -> Bool {
        let x = Int(point.x.rounded(.down)), y = Int(point.y.rounded(.down))
        guard x >= 0, y >= 0, x < width, y < height, let data = context.data else { return false }
        return data.load(fromByteOffset: (y * width + x) * 4 + 3, as: UInt8.self) > 127
    }

    func paintedPoints() -> [CGPoint] {
        (0..<height).flatMap { y in
            (0..<width).map { CGPoint(x: Double($0) + 0.5, y: Double(y) + 0.5) }
        }
        .filter(isPainted)
    }
}
