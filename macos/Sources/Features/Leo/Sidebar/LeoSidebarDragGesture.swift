import AppKit

/// A plain press on an agent row or tile: the row's own, from mouse-down to
/// mouse-up, so the list never tracks it. It becomes a drag once it has
/// moved `dragThreshold` from where it went down, and is a click when it is
/// released on the row before that. Pure; `LeoSidebarDragController` feeds it
/// the mouse events and swallows the ones the row owns.
struct LeoSidebarDragGesture: Equatable {
    /// How far a press moves, in points, before it is a drag.
    static let dragThreshold: CGFloat = 4

    enum Button: Equatable { case primary, secondary }

    /// A release that is a row click: the release's modifiers and click count.
    struct Click: Equatable {
        let modifiers: NSEvent.ModifierFlags
        let count: Int
    }

    enum Output: Equatable {
        case none
        /// Start the drag now; reported once per press.
        case beginDrag
        case click(Click)
    }

    private enum State: Equatable {
        case idle
        /// Held where it went down; still a click.
        case pressed(origin: CGPoint)
        /// Became a drag; its release is no click.
        case dragging
    }

    private var state = State.idle

    /// Whether a press the row owns is held (pressed or dragging).
    var ownsPress: Bool { state != .idle }

    /// A press. Only a primary-button press on the row's click region is the
    /// row's (`isOnRow`: not the chevron, not the task indicator); a
    /// Control-click is the context menu. Returns whether the row owns it.
    /// A press starts over even if the last one never saw its release (a drag
    /// session takes it).
    mutating func down(at point: CGPoint, button: Button, modifiers: NSEvent.ModifierFlags, isOnRow: Bool) -> Bool {
        let owns = button == .primary && !modifiers.contains(.control) && isOnRow
        state = owns ? .pressed(origin: point) : .idle
        return owns
    }

    /// The pointer moved with the button held.
    mutating func moved(to point: CGPoint) -> Output {
        guard case .pressed(let origin) = state,
              hypot(point.x - origin.x, point.y - origin.y) >= Self.dragThreshold else { return .none }
        state = .dragging
        return .beginDrag
    }

    /// The drag's session ended; it took the mouse-up. A press that has
    /// begun since stays held.
    mutating func dragEnded() {
        if state == .dragging { state = .idle }
    }

    /// The button came up, on the row (`isOnRow`) or off it: a click when the
    /// press never became a drag and ends on the row.
    mutating func up(isOnRow: Bool, modifiers: NSEvent.ModifierFlags, clickCount: Int) -> Output {
        defer { state = .idle }
        guard case .pressed = state, isOnRow else { return .none }
        return .click(Click(modifiers: modifiers, count: clickCount))
    }

    /// Of the handles under a press, the one it belongs to: the innermost,
    /// as a header's title (its click toggles) sits inside the header.
    static func innermost<Candidate>(_ candidates: [Candidate], frame: (Candidate) -> CGRect) -> Candidate? {
        candidates.min { area(frame($0)) < area(frame($1)) }
    }

    private static func area(_ rect: CGRect) -> CGFloat { rect.width * rect.height }
}
