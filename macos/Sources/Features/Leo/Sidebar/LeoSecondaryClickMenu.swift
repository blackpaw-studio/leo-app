import AppKit
import SwiftUI

/// The context menu of an agent drawn as a tile, chip or card (B-504).
///
/// A grid section is one list row holding many agents, and a SwiftUI list
/// hands a right click to the row, whose menu is the first `.contextMenu`
/// inside it: every tile opened the first agent's menu. This view backs one
/// tile and claims only the secondary clicks that land on it, popping up
/// `menu` (the tile's own agent's) as an AppKit menu. Like
/// `LeoRowClickCatcher` it reads the click from a local event monitor and
/// takes no part in hit testing, so primary clicks, drags and the list's own
/// handling are untouched.
///
/// `NSHostingMenu` needs macOS 14.4 and the deployment target is 13.0, so
/// older systems (B-512) pop up a hand-built `NSMenu` of the same agent
/// instead (`nodes`). `usesHostedMenu` is the seam between the two.
struct LeoSecondaryClickMenu: NSViewRepresentable {
    let nodes: () -> [LeoMenuNode]
    /// Runs before the menu opens: this view consumes the click, so nothing
    /// else hears of it.
    var willOpen: () -> Void = {}

    func makeNSView(context: Context) -> LeoSecondaryClickMenuView { LeoSecondaryClickMenuView() }

    func updateNSView(_ view: LeoSecondaryClickMenuView, context: Context) {
        view.nodes = nodes
        view.willOpen = willOpen
        view.usesHostedMenu = context.environment.leoUsesHostedMenu
        view.isEnabled = context.environment.isEnabled
    }
}

private struct LeoUsesHostedMenuKey: EnvironmentKey {
    static let defaultValue: Bool = {
        if #available(macOS 14.4, *) { true } else { false }
    }()
}

extension EnvironmentValues {
    /// Whether a grid tile's menu is an `NSHostingMenu` (macOS 14.4+) rather
    /// than a hand-built `NSMenu`. Tests set it to reach the older path.
    var leoUsesHostedMenu: Bool {
        get { self[LeoUsesHostedMenuKey.self] }
        set { self[LeoUsesHostedMenuKey.self] = newValue }
    }
}

final class LeoSecondaryClickMenuView: NSView {
    var nodes: () -> [LeoMenuNode] = { [] }
    var usesHostedMenu = false
    var isEnabled = true
    var willOpen: () -> Void = {}
    /// Blocks until the menu closes; tests replace it.
    var popUp: (NSMenu, NSEvent, NSView) -> Void = { NSMenu.popUpContextMenu($0, with: $1, for: $2) }
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeMonitor()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            guard let self, let menu = menu(for: event) else { return event }
            willOpen()
            popUp(menu, event, self)
            return nil
        }
    }

    deinit { removeMonitor() }

    /// Whether `event` is a secondary click: the right button, or a Control-click.
    static func isSecondaryClick(_ event: NSEvent) -> Bool {
        switch event.type {
        case .rightMouseDown: true
        case .leftMouseDown: event.modifierFlags.contains(.control)
        default: false
        }
    }

    /// The tile's menu when `event` is a secondary click on this tile, else
    /// nil. Not while the window shows a sheet or the app runs a modal window:
    /// the sidebar is blocked then.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard isEnabled, Self.isSecondaryClick(event), window?.attachedSheet == nil, NSApp.modalWindow == nil,
              leoRowContains(event, region: LeoRowClickRegion()) else { return nil }
        if usesHostedMenu, #available(macOS 14.4, *) { return NSHostingMenu(rootView: LeoMenuNodesView(nodes: nodes)) }
        return LeoMenuNode.makeMenu(nodes())
    }

    private func removeMonitor() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }
}
