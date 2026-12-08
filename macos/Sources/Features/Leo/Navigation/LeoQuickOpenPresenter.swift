import AppKit

/// A transparent sheet over the editor column that holds the Quick Open panel (plan decision 11:
/// a view overlay, not a window, so focus stays in the window and it shows in captures). A click
/// outside the panel dismisses it.
final class LeoQuickOpenOverlayView: NSView {
    static let topInset: CGFloat = 64
    static let sideMargin: CGFloat = 16

    private let panel: LeoQuickOpenView
    private let shadowHost = NSView()
    var onClickOutside: () -> Void = {}

    init(panel: LeoQuickOpenView) {
        self.panel = panel
        super.init(frame: .zero)
        shadowHost.wantsLayer = true
        shadowHost.shadow = NSShadow()
        shadowHost.layer?.shadowColor = NSColor.black.cgColor
        shadowHost.layer?.shadowOpacity = 0.35
        shadowHost.layer?.shadowRadius = 22
        shadowHost.layer?.shadowOffset = CGSize(width: 0, height: -8)
        shadowHost.translatesAutoresizingMaskIntoConstraints = false
        panel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(shadowHost)
        shadowHost.addSubview(panel)
        let preferred = shadowHost.widthAnchor.constraint(equalToConstant: LeoQuickOpenView.width)
        preferred.priority = .defaultHigh
        NSLayoutConstraint.activate([
            shadowHost.topAnchor.constraint(equalTo: topAnchor, constant: Self.topInset),
            shadowHost.centerXAnchor.constraint(equalTo: centerXAnchor),
            shadowHost.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -2 * Self.sideMargin),
            preferred,
            panel.topAnchor.constraint(equalTo: shadowHost.topAnchor),
            panel.bottomAnchor.constraint(equalTo: shadowHost.bottomAnchor),
            panel.leadingAnchor.constraint(equalTo: shadowHost.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: shadowHost.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    /// The sheet takes every click, so nothing under it is hit while the panel is up.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit ?? (bounds.contains(convert(point, from: superview)) ? self : nil)
    }

    override func mouseDown(with event: NSEvent) {
        if !shadowHost.frame.contains(convert(event.locationInWindow, from: nil)) { onClickOutside() }
    }
}

/// Shows Quick Open over a window's editor column and takes it away (⌘P). It owns one panel at a
/// time: ⌘P with the panel up refocuses its field.
@MainActor final class LeoQuickOpenPresenter {
    /// A controller for the row the window shows; nil when there is no workspace to list.
    private let makeController: @MainActor () -> LeoQuickOpenController?
    /// The view the overlay covers.
    private let hostView: @MainActor () -> NSView?
    private(set) var controller: LeoQuickOpenController?
    private var overlay: LeoQuickOpenOverlayView?
    private(set) var panel: LeoQuickOpenView?
    private weak var previousResponder: NSResponder?
    private var mouseMonitor: Any?

    init(makeController: @escaping @MainActor () -> LeoQuickOpenController?, hostView: @escaping @MainActor () -> NSView?) {
        self.makeController = makeController
        self.hostView = hostView
    }

    var isPresented: Bool { overlay != nil }

    /// Opens the panel, or refocuses it, with `query` in the field when given (⇧⌘O asks for `@`).
    /// Returns once the file list has loaded (at once when cached).
    func show(query: String? = nil) async {
        if let panel {
            // Re-making a field that is already being edited ends that edit and would dismiss the panel.
            if panel.window?.firstResponder !== panel.field.currentEditor() {
                panel.window?.makeFirstResponder(panel.field)
            }
            if let query { panel.setQuery(query) }
            return
        }
        guard let host = hostView(), let controller = makeController() else {
            NSSound.beep()
            return
        }
        let panel = LeoQuickOpenView(controller: controller)
        let overlay = LeoQuickOpenOverlayView(panel: panel)
        overlay.onClickOutside = { [weak self] in self?.dismiss(restoringFocus: true) }
        controller.onFinish = { [weak self] in self?.dismiss(restoringFocus: false) }
        controller.onCancel = { [weak self] in self?.dismiss(restoringFocus: true) }
        // The focus went to another view (a keyboard move): that view keeps it.
        panel.onFocusLost = { [weak self] in self?.dismiss(restoringFocus: false) }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseDown(event) ?? event }
        }
        overlay.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(overlay, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: host.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        ])
        self.controller = controller
        self.overlay = overlay
        self.panel = panel
        previousResponder = host.window?.firstResponder
        host.window?.makeFirstResponder(panel.field)
        if let query { panel.setQuery(query) }
        await controller.present()
    }

    /// A mouse-down in the window. One outside the host (the terminal, the sidebar) dismisses
    /// the panel and gives the focus back as Esc does, then goes on to what was clicked. One
    /// inside the host is the panel's or its sheet's, which dismiss for themselves.
    func handleMouseDown(_ event: NSEvent) -> NSEvent? {
        guard let overlay, event.windowNumber == overlay.window?.windowNumber else { return event }
        if overlay.bounds.contains(overlay.convert(event.locationInWindow, from: nil)) { return event }
        dismiss(restoringFocus: true)
        return event
    }

    /// Takes the panel away. `restoringFocus` hands focus back to what had it (Esc, a click
    /// outside); after an open or a reveal it stays with whatever took it.
    func dismiss(restoringFocus: Bool) {
        guard let overlay else { return }
        let window = overlay.window
        let responder = previousResponder
        // Go to Symbol's preview goes with the panel (a jump has already taken it).
        controller?.cancelSymbols()
        controller?.onFinish = {}
        controller?.onCancel = {}
        panel?.onFocusLost = {}
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        self.overlay = nil
        overlay.removeFromSuperview()
        panel = nil
        controller = nil
        previousResponder = nil
        if restoringFocus, let responder { window?.makeFirstResponder(responder) }
    }
}

#if DEBUG
extension LeoQuickOpenPresenter: LeoQuickOpenDriving, LeoSymbolDriving {
    func fixtureShowSymbols() async {
        await show(query: "@")
        await controller?.settled()
    }

    func fixturePresent() async { await show() }

    func fixtureQuery(_ text: String) async {
        guard let controller, let panel else { return }
        panel.field.stringValue = text
        controller.setQuery(text)
        await controller.settled()
    }

    func fixtureMove(by delta: Int) { controller?.moveSelection(by: delta) }

    func fixtureAccept(_ target: LeoQuickOpenController.Target) async { await controller?.accept(target) }

    func fixtureDismiss() { dismiss(restoringFocus: true) }
}
#endif
