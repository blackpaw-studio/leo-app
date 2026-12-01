import AppKit
import SwiftUI

/// Shows one tip, anchored to a view. Calls `dismissed` once, however it closes.
@MainActor protocol LeoTipPresenting: AnyObject {
    /// Returns whether the tip is on screen. A tip that could not be shown never calls `dismissed`.
    @discardableResult
    func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void) -> Bool
    /// Closes the visible tip without calling its `dismissed`.
    func close()
}

/// A transient `NSPopover`: it never takes input, and a click outside closes it. Esc closes it too, even while
/// the terminal has focus (the popover is never key, so the key would otherwise go to the terminal).
/// (macOS 13 is the floor, so there is one presenter for every OS.)
@MainActor final class LeoPopoverTipPresenter: NSObject, LeoTipPresenting, NSPopoverDelegate {
    private static let escapeKeyCode: UInt16 = 53
    private var popover: NSPopover?
    private var dismissed: (() -> Void)?
    fileprivate var escapeMonitor: Any?

    @discardableResult
    func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void) -> Bool {
        close()
        self.dismissed = dismissed
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        let content = NSHostingController(rootView: LeoTipBody(id: id))
        // Measure the text before showing. NSPopover places itself for the content size it has at `show`; an
        // unmeasured hosting view reports a much taller size, and the popover then shrinks with its bottom edge
        // fixed, which leaves a tip that opens below its anchor (the sidebar's +) hundreds of points too low.
        content.sizingOptions = [.preferredContentSize]
        popover.contentViewController = content
        let measured = Self.measuredSize(of: content)
        if measured.width > 0, measured.height > 0 { popover.contentSize = measured }
        self.popover = popover
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        // NSPopover shows nothing, without an error, for an anchor it cannot see.
        guard popover.isShown else {
            self.popover = nil
            self.dismissed = nil
            return false
        }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Only swallow Esc for a popover that is up; otherwise it belongs to whatever has focus.
            guard event.keyCode == Self.escapeKeyCode, let popover = self?.popover, popover.isShown else { return event }
            popover.close()
            return nil
        }
        return true
    }

    /// The size the tip's content wants at its fixed width, after a layout pass.
    static func measuredSize(of controller: NSViewController) -> NSSize {
        controller.view.layoutSubtreeIfNeeded()
        return controller.view.fittingSize
    }

    func close() {
        dismissed = nil
        removeEscapeMonitor()
        popover?.close()
        popover = nil
    }

    func popoverDidClose(_ notification: Notification) {
        // A stale close (a replaced popover) must not dismiss the tip now showing.
        guard (notification.object as? NSPopover) === popover else { return }
        removeEscapeMonitor()
        popover = nil
        let done = dismissed
        dismissed = nil
        done?()
    }
}

extension LeoPopoverTipPresenter {
    fileprivate func removeEscapeMonitor() {
        if let monitor = escapeMonitor { NSEvent.removeMonitor(monitor) }
        escapeMonitor = nil
    }
}

private struct LeoTipBody: View {
    let id: LeoTipID
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(id.title).font(.headline)
            Text(id.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 260, alignment: .leading)
    }
}

/// Owns the scheduler and the anchors; views register themselves here. The
/// shared instance exists because tip anchors live deep in view trees with no
/// injection path; tests build their own.
@MainActor final class LeoTipCenter {
    /// Inert under XCTest: UI tests host real windows, and a popover (or a write to the
    /// standard defaults) there is noise.
    static let shared = LeoTipCenter(isEnabled: !isUnderTest(ProcessInfo.processInfo.environment))

    /// XCTest hosts set `XCTestConfigurationFilePath`; XCUITest launches pass `GHOSTTY_USER_DEFAULTS_SUITE`.
    static func isUnderTest(_ env: [String: String]) -> Bool {
        env["XCTestConfigurationFilePath"] != nil || env["GHOSTTY_USER_DEFAULTS_SUITE"] != nil
    }

    /// Set by the setup window: tips hold while it is open.
    var isSetupOpen: () -> Bool = { false }

    private let presenter: any LeoTipPresenting
    private let store: any LeoTipStore
    private lazy var scheduler = LeoTipScheduler(store: store, isSetupOpen: { [unowned self] in isSetupOpen() })
    private var anchors: [LeoTipID: WeakView] = [:]
    private var visible: LeoTipID?
    private let isEnabled: Bool

    private struct WeakView { weak var view: NSView? }

    init(presenter: (any LeoTipPresenting)? = nil, store: (any LeoTipStore)? = nil, isEnabled: Bool = true) {
        self.isEnabled = isEnabled
        self.presenter = presenter ?? LeoPopoverTipPresenter()
        self.store = store ?? LeoDefaultsTipStore()
    }

    /// An anchor that is not showable yet (hidden, or not laid out) is not on screen as far as the scheduler goes,
    /// so it never holds up the tips behind it; it reports again when it becomes showable.
    func anchorAppeared(_ id: LeoTipID, view: NSView) {
        guard isEnabled, Self.isReady(view) else { return }
        anchors[id] = WeakView(view: view)
        scheduler.anchorAppeared(id)
        refresh()
    }

    /// The same tip is anchored in every window, so only the registered anchor leaving counts: another window's
    /// copy hiding or closing must not withdraw the tip shown here.
    func anchorDisappeared(_ id: LeoTipID, view: NSView) {
        guard isEnabled, anchors[id]?.view === view else { return }
        anchors[id] = nil
        scheduler.anchorDisappeared(id)
        guard visible == id else { return }
        visible = nil
        presenter.close()
        scheduler.withdrawn(id)
    }

    /// Showable: in a window, not hidden (itself or an ancestor, like a collapsed sidebar), sized, and not clipped
    /// away (a sidebar still sliding in). NSPopover silently shows nothing for an anchor it cannot see.
    private static func isReady(_ view: NSView) -> Bool {
        view.window != nil && !view.isHiddenOrHasHiddenAncestor && !view.bounds.isEmpty && !view.visibleRect.isEmpty
    }

    func event(_ event: LeoTipEvent) {
        guard isEnabled else { return }
        scheduler.eventOccurred(event)
        refresh()
    }

    /// Help › Reset Tips.
    func resetAll() {
        guard isEnabled else { return }
        if visible != nil { presenter.close() }
        visible = nil
        scheduler.resetAll()
        refresh()
    }

    /// Call when setup closes, so held tips can show.
    func refresh() {
        guard isEnabled, let id = scheduler.next(), let view = anchors[id]?.view, Self.isReady(view) else { return }
        scheduler.showing(id)
        visible = id
        let isShown = presenter.present(id, from: view) { [weak self] in
            guard let self else { return }
            visible = nil
            // The setup window taking focus closes a transient popover too; that is not the person dismissing it.
            if isSetupOpen() { scheduler.withdrawn(id) } else { scheduler.dismissed(id) }
            refresh()
        }
        // It never appeared: nobody dismissed it, and it must not hold the slot against the tips behind it.
        if !isShown {
            visible = nil
            scheduler.withdrawn(id)
        }
    }
}

extension View {
    /// Marks this view as the anchor of a tip.
    func leoTip(_ id: LeoTipID, center: LeoTipCenter = .shared) -> some View {
        background(LeoTipAnchor(id: id, center: center))
    }
}

private struct LeoTipAnchor: NSViewRepresentable {
    let id: LeoTipID
    let center: LeoTipCenter

    func makeNSView(context: Context) -> AnchorView { AnchorView(id: id, center: center) }
    func updateNSView(_ view: AnchorView, context: Context) {}

    final class AnchorView: NSView {
        let id: LeoTipID
        let center: LeoTipCenter
        init(id: LeoTipID, center: LeoTipCenter) {
            self.id = id
            self.center = center
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        /// Frames sampled while waiting for the anchor to stop moving, one per display refresh.
        private static let sampleInterval: TimeInterval = 1.0 / 60
        /// Give up waiting after about a second; the center still decides whether the anchor is showable.
        private static let maxSamples = 60
        private var settleToken = 0

        override func viewDidHide() {
            super.viewDidHide()
            settleToken += 1
            center.anchorDisappeared(id, view: self)
        }

        override func viewDidUnhide() {
            super.viewDidUnhide()
            reportWhenSettled()
        }

        /// SwiftUI sizes a background view in its layout pass, after the view is already in the window.
        override func setFrameSize(_ newSize: NSSize) {
            let wasEmpty = bounds.isEmpty
            super.setFrameSize(newSize)
            if wasEmpty, !bounds.isEmpty { reportWhenSettled() }
        }

        /// Reports once the anchor's frame in the window has held still for a whole sample and it is visible. A
        /// sidebar reveal slides the anchor in over several frames; a popover pinned to it mid-slide shows nothing.
        private func reportWhenSettled(previous: NSRect? = nil, sample: Int = 0, token: Int? = nil) {
            let token = token ?? { settleToken += 1; return settleToken }()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.sampleInterval) { [weak self] in
                guard let self, window != nil, token == settleToken else { return }
                let frame = convert(bounds, to: nil)
                if (frame == previous && !visibleRect.isEmpty) || sample >= Self.maxSamples {
                    center.anchorAppeared(id, view: self)
                } else {
                    reportWhenSettled(previous: frame, sample: sample + 1, token: token)
                }
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return center.anchorDisappeared(id, view: self) }
            reportWhenSettled()
        }
    }
}
