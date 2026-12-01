import AppKit
import SwiftUI

/// Shows one tip, anchored to a view. Calls `dismissed` once, however it closes.
@MainActor protocol LeoTipPresenting: AnyObject {
    func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void)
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

    func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void) {
        close()
        self.dismissed = dismissed
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: LeoTipBody(id: id))
        self.popover = popover
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == Self.escapeKeyCode, let popover = self?.popover else { return event }
            popover.close()
            return nil
        }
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

    func anchorAppeared(_ id: LeoTipID, view: NSView) {
        guard isEnabled else { return }
        anchors[id] = WeakView(view: view)
        scheduler.anchorAppeared(id)
        refresh()
    }

    func anchorDisappeared(_ id: LeoTipID) {
        guard isEnabled else { return }
        anchors[id] = nil
        scheduler.anchorDisappeared(id)
        guard visible == id else { return }
        visible = nil
        presenter.close()
        scheduler.withdrawn(id)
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
        guard isEnabled, let id = scheduler.next(), let view = anchors[id]?.view, view.window != nil else { return }
        scheduler.showing(id)
        visible = id
        // The popover pins to the anchor's frame at show time; settle pending layout first, since setup closing
        // can land between a SwiftUI update and its layout pass.
        presenter.present(id, from: view) { [weak self] in
            guard let self else { return }
            visible = nil
            // The setup window taking focus closes a transient popover too; that is not the person dismissing it.
            if isSetupOpen() { scheduler.withdrawn(id) } else { scheduler.dismissed(id) }
            refresh()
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

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return center.anchorDisappeared(id) }
            // Wait a runloop turn so the anchor has its final frame.
            DispatchQueue.main.async { [weak self] in
                guard let self, window != nil else { return }
                center.anchorAppeared(id, view: self)
            }
        }
    }
}
