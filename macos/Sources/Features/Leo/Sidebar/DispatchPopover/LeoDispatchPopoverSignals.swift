import AppKit

/// What the controller listens to only while it has something to lose: presses
/// while resting or open, and Esc and the pointer outside the list while open.
@MainActor final class LeoDispatchPopoverSignals: NSResponder {
    private let pressed: () -> Void
    private let escaped: () -> Void
    private let moved: () -> Void
    private var pressMonitor: Any?
    private var escapeMonitor: LeoEscapeMonitor?
    private var areas: [(view: NSView, area: NSTrackingArea)] = []
    private weak var popover: NSWindow?

    init(pressed: @escaping () -> Void, escaped: @escaping () -> Void, moved: @escaping () -> Void) {
        self.pressed = pressed
        self.escaped = escaped
        self.moved = moved
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Installs or drops the monitors to match: `sidebar` and `popover` are the
    /// two windows while the popover is open, else nil.
    func listen(toPresses: Bool, sidebar: NSWindow?, popover: NSWindow?) {
        listen(toPresses: toPresses)
        if popover == nil {
            escapeMonitor = nil
        } else if escapeMonitor == nil {
            let escaped = escaped
            escapeMonitor = LeoEscapeMonitor(onEscape: { escaped() })
        }
        guard popover !== self.popover else { return }
        self.popover = popover
        areas.forEach { $0.view.removeTrackingArea($0.area) }
        areas = []
        // The popover is never key, so its area can't ask for a key window.
        if let view = sidebar?.contentView, popover != nil { track(view, .activeInKeyWindow) }
        if let view = popover?.contentView { track(view, .activeAlways) }
    }

    private func listen(toPresses: Bool) {
        guard toPresses else {
            if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
            pressMonitor = nil
            return
        }
        guard pressMonitor == nil else { return }
        pressMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window == nil || event.window !== self.popover { self.pressed() }
            }
            return event
        }
    }

    private func track(_ view: NSView, _ activity: NSTrackingArea.Options) {
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .inVisibleRect, activity], owner: self)
        view.addTrackingArea(area)
        areas.append((view, area))
    }

    override func mouseMoved(with event: NSEvent) { moved() }
    override func mouseEntered(with event: NSEvent) { moved() }
    override func mouseExited(with event: NSEvent) { moved() }
}
