import AppKit
import SwiftUI

/// Shows one tip, anchored to a view. Calls `dismissed` once, however it closes.
@MainActor protocol LeoTipPresenting: AnyObject {
    func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void)
}

/// A transient `NSPopover`: it never takes input, and a click outside or Esc closes it.
/// (macOS 13 is the floor, so there is one presenter for every OS.)
@MainActor final class LeoPopoverTipPresenter: NSObject, LeoTipPresenting, NSPopoverDelegate {
    private var popover: NSPopover?
    private var dismissed: (() -> Void)?

    func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void) {
        self.dismissed = dismissed
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: LeoTipBody(id: id))
        self.popover = popover
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
        let done = dismissed
        dismissed = nil
        done?()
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
    static let shared = LeoTipCenter()

    /// Set by the setup window: tips hold while it is open.
    var isSetupOpen: () -> Bool = { false }

    private let presenter: any LeoTipPresenting
    private let store: any LeoTipStore
    private lazy var scheduler = LeoTipScheduler(store: store, isSetupOpen: { [unowned self] in isSetupOpen() })
    private var anchors: [LeoTipID: WeakView] = [:]

    private struct WeakView { weak var view: NSView? }

    init(presenter: (any LeoTipPresenting)? = nil, store: (any LeoTipStore)? = nil) {
        self.presenter = presenter ?? LeoPopoverTipPresenter()
        self.store = store ?? LeoDefaultsTipStore()
    }

    func anchorAppeared(_ id: LeoTipID, view: NSView) {
        anchors[id] = WeakView(view: view)
        scheduler.anchorAppeared(id)
        refresh()
    }

    func anchorDisappeared(_ id: LeoTipID) {
        anchors[id] = nil
        scheduler.anchorDisappeared(id)
    }

    func event(_ event: LeoTipEvent) {
        scheduler.eventOccurred(event)
        refresh()
    }

    /// Help › Reset Tips.
    func resetAll() {
        scheduler.resetAll()
        refresh()
    }

    /// Call when setup closes, so held tips can show.
    func refresh() {
        guard let id = scheduler.next(), let view = anchors[id]?.view, view.window != nil else { return }
        scheduler.showing(id)
        presenter.present(id, from: view) { [weak self] in
            self?.scheduler.dismissed(id)
            self?.refresh()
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
