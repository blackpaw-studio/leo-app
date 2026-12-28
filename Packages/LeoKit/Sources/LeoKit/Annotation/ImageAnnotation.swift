import CoreGraphics
import Foundation

/// The marks on one image, with their undo and redo history. Every edit
/// returns a new value; an edit that changes nothing is not an undo step.
public struct ImageAnnotation: Equatable, Sendable {
    /// The upright image's size in pixels.
    public let pixelSize: CGSize
    public private(set) var marks: [ImageMark] = []
    private var past: [[ImageMark]] = []
    private var future: [[ImageMark]] = []

    public init(pixelSize: CGSize) {
        self.pixelSize = pixelSize
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    public func adding(_ mark: ImageMark) -> Self {
        changing(to: marks + [mark.with(mark.shape.clampedToImage)])
    }

    /// Replaces the mark with the same id, keeping its place in the stack.
    public func replacing(_ mark: ImageMark) -> Self {
        let clamped = mark.with(mark.shape.clampedToImage)
        return changing(to: marks.map { $0.id == mark.id ? clamped : $0 })
    }

    /// Moves a mark by a distance in image-normalized units, stopping at the
    /// image's edges.
    public func moving(_ id: UUID, by vector: CGVector) -> Self {
        guard let mark = marks.first(where: { $0.id == id }) else { return self }
        let (shape, extent) = placed(mark)
        // A mark already past an edge is never pushed by the clamp itself.
        let clamped = CGVector(
            dx: min(max(vector.dx, min(-extent.minX, 0)), max(1 - extent.maxX, 0)),
            dy: min(max(vector.dy, min(-extent.minY, 0)), max(1 - extent.maxY, 0))
        )
        guard clamped != .zero else { return self }
        return replacing(mark.with(shape.translated(by: clamped)))
    }

    public func removing(_ id: UUID) -> Self {
        changing(to: marks.filter { $0.id != id })
    }

    public func clearingAll() -> Self {
        changing(to: [])
    }

    public func undoing() -> Self {
        guard let previous = past.last else { return self }
        var next = self
        next.past.removeLast()
        next.future.append(marks)
        next.marks = previous
        return next
    }

    public func redoing() -> Self {
        guard let following = future.last else { return self }
        var next = self
        next.future.removeLast()
        next.past.append(marks)
        next.marks = following
        return next
    }

    /// The mark's shape and the box that has to stay in the image. Text is
    /// taken from where it shows, which the layout may have shifted.
    private func placed(_ mark: ImageMark) -> (ImageMark.Shape, CGRect) {
        guard case .text(let text, let origin) = mark.shape else { return (mark.shape, mark.shape.extent) }
        let layout = ImageAnnotationTextLayout(text, at: origin, pixelSize: pixelSize)
        let shown = CGPoint(x: layout.origin.x / pixelSize.width, y: layout.origin.y / pixelSize.height)
        return (.text(text, at: shown), ImageAnnotationRenderer.bounds(of: mark, pixelSize: pixelSize))
    }

    private func changing(to newMarks: [ImageMark]) -> Self {
        guard newMarks != marks else { return self }
        var next = self
        next.past.append(marks)
        next.future = []
        next.marks = newMarks
        return next
    }
}
