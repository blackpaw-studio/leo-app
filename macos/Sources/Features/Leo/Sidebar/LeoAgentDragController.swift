import AppKit

/// Starts agent drags in AppKit, from one app-wide local event monitor.
///
/// SwiftUI's `.onDrag` on a `List` row goes through the list's own drag
/// tracking, which worked once per launch, then lagged and froze the app.
/// Here the list never learns a drag happened: a handle under each row or
/// tile (`LeoAgentDragHandleView`) only says where it is and what it drags,
/// and this controller turns a press that moves far enough into an
/// `NSDraggingSession`, whose end always reaches `draggingSession(_:endedAt:operation:)`.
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
    /// its drag is under way. The list selects the row under the pointer on
    /// the first move it sees and as a drag starts; neither is a click.
    var isPressingAgent: Bool { press != nil || !sessions.isEmpty }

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

    /// Reads only the event itself, so a drag starts in a window that isn't
    /// key too. Never swallows a down or an up: the list still selects, and
    /// the rows' click catchers still see their clicks.
    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown:
            let handle = handles.allObjects.first { $0.takesPress(event) }
            press = handle.flatMap { handle in handle.dragged.map { Press(handle: handle, dragged: $0) } }
            gesture.down(at: event.locationInWindow, button: .primary, modifiers: event.modifierFlags, isOnRow: press != nil)
            return event
        case .leftMouseDragged:
            guard gesture.moved(to: event.locationInWindow) == .beginDrag else { return event }
            defer { press = nil }
            guard let press, let handle = press.handle, handle.window === event.window else { return event }
            begin(press.dragged, from: handle, with: event)
            // The session owns the pointer from here; the list never sees this move.
            return nil
        case .leftMouseUp:
            gesture.up()
            press = nil
            return event
        default:
            return event
        }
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
        guard let payload = sessions.removeValue(forKey: ObjectIdentifier(session)) else { return }
        drags.sessionEnded(payload: payload)
    }
}

