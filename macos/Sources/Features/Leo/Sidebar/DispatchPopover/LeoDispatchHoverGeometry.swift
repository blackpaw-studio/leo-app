import Foundation

/// Where the pointer is, and which way it is going, for `LeoDispatchHover`.
/// All frames and points are in one coordinate space.
enum LeoDispatchHoverGeometry {
    /// How far outside the popover a heading may aim and still count.
    static let aim: CGFloat = 8

    /// The popover lies over the grid, so it wins over an anchor under it.
    static func region(
        at point: CGPoint, popover: CGRect?, anchors: [(id: LeoAgentRow.ID, frame: CGRect)]
    ) -> LeoDispatchHover.Region {
        if let popover, popover.contains(point) { return .popover }
        return anchors.first { $0.frame.contains(point) }.map { .agent($0.id) } ?? .elsewhere
    }

    /// Whether the ray from `from` through `to` reaches `rect`, grown by `aim`.
    static func isHeading(from: CGPoint, to: CGPoint, toward rect: CGRect) -> Bool {
        let target = rect.insetBy(dx: -aim, dy: -aim)
        let direction = CGVector(dx: to.x - from.x, dy: to.y - from.y)
        guard direction.dx != 0 || direction.dy != 0 else { return false }
        // The distances along the ray at which it is inside the rect, per axis.
        var entry: CGFloat = 0
        var exit = CGFloat.infinity
        for (start, step, low, high) in [
            (from.x, direction.dx, target.minX, target.maxX), (from.y, direction.dy, target.minY, target.maxY),
        ] {
            guard step != 0 else {
                if start < low || start > high { return false }
                continue
            }
            let near = (low - start) / step, far = (high - start) / step
            entry = max(entry, min(near, far))
            exit = min(exit, max(near, far))
        }
        return entry <= exit
    }
}
