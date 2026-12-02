import AppKit

/// Click or drag: a press on an agent row or tile becomes a drag once it has
/// moved `dragThreshold` from where it went down, and anything short of that
/// stays a click. Pure; `LeoAgentDragController` feeds it the mouse events.
struct LeoAgentDragGesture: Equatable {
    /// How far a press moves, in points, before it is a drag.
    static let dragThreshold: CGFloat = 4

    enum Button: Equatable { case primary, secondary }

    enum Output: Equatable {
        case none
        /// Start the drag now; reported once per press.
        case beginDrag
    }

    /// Where the armed press went down; nil when no press is armed.
    private var origin: CGPoint?

    /// A press. Only a primary-button press on the row's click region arms
    /// (`isOnRow`: not the chevron, not the task indicator). A Control-click
    /// is the context menu, so it never drags.
    mutating func down(at point: CGPoint, button: Button, modifiers: NSEvent.ModifierFlags, isOnRow: Bool) {
        let arms = button == .primary && !modifiers.contains(.control) && isOnRow
        origin = arms ? point : nil
    }

    /// The pointer moved with the button held.
    mutating func moved(to point: CGPoint) -> Output {
        guard let origin, hypot(point.x - origin.x, point.y - origin.y) >= Self.dragThreshold else { return .none }
        self.origin = nil
        return .beginDrag
    }

    /// The press ended: the next one starts over.
    mutating func up() { origin = nil }
}
