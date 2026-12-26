import AppKit
import SwiftUI

/// Behind each grid member: where its agent is, for the pointer and for the
/// popover to sit beside. It takes no part in hit testing.
struct LeoDispatchPopoverAnchor: NSViewRepresentable {
    let controller: LeoDispatchPopoverController
    let agent: LeoAgentRow.ID

    func makeNSView(context: Context) -> LeoDispatchPopoverAnchorView {
        LeoDispatchPopoverAnchorView(controller: controller, agent: agent)
    }

    func updateNSView(_ view: LeoDispatchPopoverAnchorView, context: Context) { view.agent = agent }
}

final class LeoDispatchPopoverAnchorView: NSView {
    /// SwiftUI may reuse the view for another agent.
    var agent: LeoAgentRow.ID
    private weak var controller: LeoDispatchPopoverController?

    init(controller: LeoDispatchPopoverController, agent: LeoAgentRow.ID) {
        self.controller = controller
        self.agent = agent
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The part of it on screen, in screen coordinates; nil when none shows.
    var frameOnScreen: CGRect? {
        guard let window, !isHiddenOrHasHiddenAncestor else { return nil }
        let shown = visibleRect.intersection(bounds)
        guard !shown.isEmpty else { return nil }
        return window.convertToScreen(convert(shown, to: nil))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { controller?.unregister(self) } else { controller?.register(self) }
    }
}

/// Behind the sidebar list: the pointer over it, and what about the list or its
/// window closes the popover at once.
struct LeoDispatchPopoverArea: NSViewRepresentable {
    let controller: LeoDispatchPopoverController

    func makeNSView(context: Context) -> LeoDispatchPopoverAreaView { LeoDispatchPopoverAreaView(controller: controller) }

    func updateNSView(_ view: LeoDispatchPopoverAreaView, context: Context) {}
}

final class LeoDispatchPopoverAreaView: NSView {
    private weak var controller: LeoDispatchPopoverController?
    private var windowObservers: [NSObjectProtocol] = []
    private var scrollObservers: [NSObjectProtocol] = []
    private weak var clipView: NSClipView?
    private var scrolledTo = CGPoint.zero
    private var pointerArea: NSTrackingArea?

    init(controller: LeoDispatchPopoverController) {
        self.controller = controller
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        (windowObservers + scrollObservers).forEach(NotificationCenter.default.removeObserver)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .inVisibleRect, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) { controller?.pointerMoved() }
    override func mouseEntered(with event: NSEvent) { controller?.pointerMoved() }
    override func mouseExited(with event: NSEvent) { controller?.pointerMoved() }

    override func viewDidHide() {
        super.viewDidHide()
        controller?.dismiss()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        guard let window else {
            controller?.dismiss()
            return
        }
        windowObservers = [NSWindow.willBeginSheetNotification, NSWindow.didResignKeyNotification, NSWindow.willCloseNotification]
            .map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.controller?.dismiss() }
                }
            }
        observeScroll()
    }

    /// The list's table can arrive after this view, so each layout looks again.
    override func layout() {
        super.layout()
        observeScroll()
    }

    private func observeScroll() {
        guard clipView?.window == nil, let found = LeoTerminalsViewport.tableScrollView(behind: self) else { return }
        scrollObservers.forEach(NotificationCenter.default.removeObserver)
        let clip = found.contentView
        clip.postsBoundsChangedNotifications = true
        clipView = clip
        scrolledTo = clip.bounds.origin
        scrollObservers = [
            NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.scrolled() }
            },
            // The list holding its rows in place moves nothing on screen.
            NotificationCenter.default.addObserver(forName: .leoSidebarWillHoldScroll, object: clip, queue: nil) { [weak self] note in
                let origin = note.userInfo?[LeoSidebarScrollHold.originKey] as? CGPoint
                MainActor.assumeIsolated { if let origin { self?.scrolledTo = origin } }
            },
            // Rows that did move on screen may have taken the popover's agent along.
            NotificationCenter.default.addObserver(forName: .leoSidebarRowsDidMove, object: clip, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.controller?.rowsMoved() }
            },
        ]
    }

    private func scrolled() {
        guard let clipView, clipView.bounds.origin != scrolledTo else { return }
        scrolledTo = clipView.bounds.origin
        controller?.dismiss()
    }
}
