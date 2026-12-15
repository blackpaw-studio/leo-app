/// Tells a real repeat click from one the list shifted under. A double-click
/// that reveals or hides rows (the first click on "N stopped", or on a row
/// below a selected stopped agent that then hides) leaves the second press on
/// whatever row now sits under the pointer, though AppKit still counts it as
/// `clickCount == 2`. Pure; `LeoSidebarDragController` feeds it every
/// left mouse-down.
struct LeoSidebarRepeatClickGuard: Equatable {
    /// The item under the previous and the current left mouse-down; nil when
    /// the press was off every drag handle (the "N stopped" row, a chevron).
    private var previous: LeoSidebarDragItem?
    private var current: LeoSidebarDragItem?

    /// A left mouse-down, on `item` or off the handles.
    mutating func pressed(on item: LeoSidebarDragItem?) {
        previous = current
        current = item
    }

    /// Whether the release of the current press is no click: a repeat
    /// (`clickCount > 1`) whose press landed on another item than the one before it.
    func dropsRelease(clickCount: Int) -> Bool {
        clickCount > 1 && previous != current
    }
}
