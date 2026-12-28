import CoreGraphics

/// Converts between an overlay's view coordinates and image-normalized ones.
public struct ImageAnnotationViewport: Equatable, Sendable {
    public let pixelSize: CGSize
    /// Where the whole image currently is, in overlay coordinates, y down.
    public let imageRect: CGRect

    public init(pixelSize: CGSize, imageRect: CGRect) {
        self.pixelSize = pixelSize
        self.imageRect = imageRect
    }

    /// Unclamped: points outside the image fall outside 0...1.
    public func normalized(_ viewPoint: CGPoint) -> CGPoint {
        guard imageRect.width > 0, imageRect.height > 0 else { return .zero }
        return CGPoint(
            x: (viewPoint.x - imageRect.minX) / imageRect.width,
            y: (viewPoint.y - imageRect.minY) / imageRect.height
        )
    }

    public func view(_ normalized: CGPoint) -> CGPoint {
        CGPoint(
            x: imageRect.minX + normalized.x * imageRect.width,
            y: imageRect.minY + normalized.y * imageRect.height
        )
    }

    /// A length in view points as a length in image pixels.
    public func pixels(_ viewLength: CGFloat) -> CGFloat {
        guard imageRect.width > 0 else { return 0 }
        return viewLength * pixelSize.width / imageRect.width
    }
}
