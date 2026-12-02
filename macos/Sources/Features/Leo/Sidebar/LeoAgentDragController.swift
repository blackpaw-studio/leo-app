import AppKit

/// Owns plain left-presses on agent rows and tiles, from one app-wide local
/// event monitor: a press that moves far enough starts an `NSDraggingSession`,
/// and one released on its row is dispatched as the row's click.
///
/// The list never sees these presses. SwiftUI hands the list a mouse-down
/// late (a gesture recognizer's delayed event), and `NSTableView` then tracks
/// it in its own loop until a mouse-up. When the main thread lags, a drag
/// session can take that mouse-up first, and the list's loop waits for one
/// that never comes: the sidebar stops taking clicks. SwiftUI's own `.onDrag`
/// on a row worked once per launch for the same family of reasons.
///
/// A handle under each row or tile (`LeoAgentDragHandleView`) says where it
/// is, what it drags and what its click does. Right-clicks, Control-clicks
/// and presses off the rows (the chevron, the task indicator) stay the list's.
/// Drops stay with SwiftUI's `.onDrop` (`leoItemDropTarget`).
@MainActor final class LeoAgentDragController: NSObject, NSDraggingSource {
    private let drags: LeoSidebarItemDrags
    private let handles = NSHashTable<LeoAgentDragHandleView>.weakObjects()
    /// Installed with the first handle and kept for the app's life, like the
    /// app-wide sidebar model that owns this controller.
    private var monitor: Any?
    private var gesture = LeoAgentDragGesture()
    /// The handle and agent the held press went down on, captured then: rows
    /// re-sort live, so the view may back another agent by the time it moves.
    private var press: Press?
    /// Each live session's payload, to end exactly that drag.
    private var sessions: [ObjectIdentifier: String] = [:]

    private struct Press {
        weak var handle: LeoAgentDragHandleView?
        let dragged: LeoSectionDrop.Dragged
    }

    /// Whether a press on an agent row is held (it may yet become a drag) or
    /// its drag is under way: the list's selection doesn't change meanwhile.
    var isPressingAgent: Bool { gesture.ownsPress || !sessions.isEmpty }

    init(drags: LeoSidebarItemDrags) {
        self.drags = drags
    }

    func register(_ handle: LeoAgentDragHandleView) {
        handles.add(handle)
        installMonitor()
    }

    func unregister(_ handle: LeoAgentDragHandleView) {
        handles.remove(handle)
    }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? event }
        }
    }

    /// Reads only the event itself, so presses work in a window that isn't
    /// key too. Returns nil for every event of a press the row owns.
    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown: pressDown(event)
        case .leftMouseDragged: pressMoved(event)
        case .leftMouseUp: pressUp(event)
        default: event
        }
    }

    private func pressDown(_ event: NSEvent) -> NSEvent? {
        let handle = handles.allObjects.first { $0.takesPress(event) }
        let owns = gesture.down(at: event.locationInWindow, button: .primary, modifiers: event.modifierFlags, isOnRow: handle != nil)
        press = owns ? handle.flatMap { handle in handle.dragged.map { Press(handle: handle, dragged: $0) } } : nil
        return owns ? nil : event
    }

    private func pressMoved(_ event: NSEvent) -> NSEvent? {
        guard gesture.ownsPress else { return event }
        if gesture.moved(to: event.locationInWindow) == .beginDrag,
           let press, let handle = press.handle, handle.window === event.window {
            begin(press.dragged, from: handle, with: event)
        }
        return nil
    }

    private func pressUp(_ event: NSEvent) -> NSEvent? {
        guard gesture.ownsPress else { return event }
        let pressed = press
        press = nil
        // Still the same agent's row under the pointer: a rebind to another
        // agent, or a release elsewhere, is no click.
        let handle = pressed?.handle.flatMap { $0.dragged == pressed?.dragged && $0.takesPress(event) ? $0 : nil }
        let output = gesture.up(isOnRow: handle != nil, modifiers: event.modifierFlags, clickCount: event.clickCount)
        if case .click(let click) = output { handle?.performClick(click) }
        return nil
    }

    private func begin(_ dragged: LeoSectionDrop.Dragged, from handle: LeoAgentDragHandleView, with event: NSEvent) {
        let payload = drags.begin(dragged)
        let item = NSDraggingItem(pasteboardWriter: drags.pasteboardItem(payload: payload, type: .leoSidebarAgent))
        item.setDraggingFrame(handle.bounds, contents: handle.dragImage())
        let session = handle.beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        sessions[ObjectIdentifier(session)] = payload
    }

    // MARK: NSDraggingSource

    /// A move inside the app; nothing outside it (Finder, other apps) takes the drop.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        gesture.dragEnded()
        guard let payload = sessions.removeValue(forKey: ObjectIdentifier(session)) else { return }
        drags.sessionEnded(payload: payload)
    }
}

