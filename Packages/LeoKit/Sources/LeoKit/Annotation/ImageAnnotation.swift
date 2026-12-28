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
        let extent = mark.shape.extent
        let clamped = CGVector(
            dx: min(max(vector.dx, -extent.minX), 1 - extent.maxX),
            dy: min(max(vector.dy, -extent.minY), 1 - extent.maxY)
        )
        guard clamped != .zero else { return self }
        return replacing(mark.with(mark.shape.translated(by: clamped)))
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

    private func changing(to newMarks: [ImageMark]) -> Self {
        guard newMarks != marks else { return self }
        var next = self
        next.past.append(marks)
        next.future = []
        next.marks = newMarks
        return next
    }
}
