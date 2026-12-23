import AppKit

/// Told of each press the drag monitor takes for itself, which other event
/// monitors never see.
@MainActor protocol LeoSidebarPressObserver: AnyObject {
    func sidebarPressed()
}

/// Owns plain left-presses on whatever the sidebar drags -- agent rows and
/// tiles, user-section headers, and the machine, Terminals and plugin
/// headers -- from one app-wide local event monitor: a press that moves far
/// enough starts an `NSDraggingSession`, and one released where it went down
/// is dispatched as that row's or header's click.
///
/// The list never sees these presses. SwiftUI hands the list a mouse-down
/// late (a gesture recognizer's delayed event), and `NSTableView` then tracks
/// it in its own loop until a mouse-up. When the main thread lags, a drag
/// session can take that mouse-up first, and the list's loop waits for one
/// that never comes: the sidebar stops taking clicks. SwiftUI's own `.onDrag`
/// did that, so nothing in the sidebar's list uses it.
///
/// A handle under each draggable view (`LeoSidebarDragHandleView`) says where
/// it is, what it drags and what its click does. Right-clicks, Control-clicks
/// and presses off the handles (a row's chevron, its task indicator) stay the
/// list's. Drops stay with SwiftUI's `.onDrop` (`leoItemDropTarget`,
/// `leoSidebarSectionDropTarget`), which read the payload off the drag
/// pasteboard.
@MainActor final class LeoSidebarDragController: NSObject, NSDraggingSource {
    private let itemDrags: LeoSidebarItemDrags
    private let sectionDrags: LeoSidebarSectionDrags
    private let handles = NSHashTable<LeoSidebarDragHandleView>.weakObjects()
    private let pressObservers = NSHashTable<AnyObject>.weakObjects()
    /// Installed with the first handle and kept for the app's life, like the
    /// app-wide sidebar model that owns this controller.
    private var monitor: Any?
    private var gesture = LeoSidebarDragGesture()
    /// The handle and item the held press went down on, captured then: rows
    /// re-sort live, so the view may back another agent by the time it moves.
    private var press: Press?
    /// Every left press's item, to tell a repeat click from one the list shifted under.
    private var repeatGuard = LeoSidebarRepeatClickGuard()
    /// Each live session's drag, to end exactly that drag.
    private var sessions: [ObjectIdentifier: (item: LeoSidebarDragItem, payload: String)] = [:]

    private struct Press {
        weak var handle: LeoSidebarDragHandleView?
        let item: LeoSidebarDragItem
    }

    /// Whether a press on a handle is held (it may yet become a drag) or its
    /// drag is under way: the list's selection doesn't change meanwhile.
    var isPressing: Bool { gesture.ownsPress || !sessions.isEmpty }

    init(itemDrags: LeoSidebarItemDrags, sectionDrags: LeoSidebarSectionDrags) {
        self.itemDrags = itemDrags
        self.sectionDrags = sectionDrags
    }

    func register(_ handle: LeoSidebarDragHandleView) {
        handles.add(handle)
        installMonitor()
    }

    func unregister(_ handle: LeoSidebarDragHandleView) {
        handles.remove(handle)
    }

    /// `observer` is held weakly.
    func observePresses(_ observer: any LeoSidebarPressObserver) {
        pressObservers.add(observer)
    }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? event }
        }
    }

    /// Reads only the event itself, so presses work in a window that isn't
    /// key too. Returns nil for the events of a press a handle owns.
    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown: pressDown(event)
        case .leftMouseDragged: pressMoved(event)
        case .leftMouseUp: pressUp(event)
        default: event
        }
    }

    private func pressDown(_ event: NSEvent) -> NSEvent? {
        let candidates = handles.allObjects.filter { $0.takesPress(event) }
        let handle = LeoSidebarDragGesture.innermost(candidates) { $0.frameInWindow }
        repeatGuard.pressed(on: handle?.item)
        let owns = gesture.down(at: event.locationInWindow, button: .primary, modifiers: event.modifierFlags, isOnRow: handle != nil)
        press = owns ? handle.flatMap { handle in handle.item.map { Press(handle: handle, item: $0) } } : nil
        if owns { pressObservers.allObjects.forEach { ($0 as? any LeoSidebarPressObserver)?.sidebarPressed() } }
        return owns ? nil : event
    }

    private func pressMoved(_ event: NSEvent) -> NSEvent? {
        guard gesture.ownsPress else { return event }
        if gesture.moved(to: event.locationInWindow) == .beginDrag,
           let press, let handle = press.handle, handle.window === event.window {
            begin(press.item, from: handle, with: event)
        }
        return nil
    }

    private func pressUp(_ event: NSEvent) -> NSEvent? {
        guard gesture.ownsPress else { return event }
        let pressed = press
        press = nil
        // Still the same item's handle under the pointer: a rebind to another
        // agent, or a release elsewhere, is no click.
        let handle = pressed?.handle.flatMap { $0.item == pressed?.item && $0.takesPress(event) ? $0 : nil }
        let output = gesture.up(isOnRow: handle != nil, modifiers: event.modifierFlags, clickCount: event.clickCount)
        if case .click(let click) = output, !repeatGuard.dropsRelease(clickCount: click.count) { handle?.performClick(click) }
        return nil
    }

    private func begin(_ item: LeoSidebarDragItem, from handle: LeoSidebarDragHandleView, with event: NSEvent) {
        let payload = switch item {
        case .item(let dragged): itemDrags.begin(dragged)
        case .section(let key): sectionDrags.begin(key)
        }
        let draggingItem = NSDraggingItem(pasteboardWriter: itemDrags.pasteboardItem(payload: payload, type: item.type))
        draggingItem.setDraggingFrame(handle.bounds, contents: handle.dragImage())
        let session = handle.beginDraggingSession(with: [draggingItem], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        sessions[ObjectIdentifier(session)] = (item, payload)
    }

    // MARK: NSDraggingSource

    /// A move inside the app; nothing outside it (Finder, other apps) takes the drop.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        gesture.dragEnded()
        guard let ended = sessions.removeValue(forKey: ObjectIdentifier(session)) else { return }
        switch ended.item {
        case .item: itemDrags.sessionEnded(payload: ended.payload)
        case .section: sectionDrags.sessionEnded(payload: ended.payload)
        }
    }
}
