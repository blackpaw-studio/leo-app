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
/// handling are untouched. (`NSHostingMenu` needs macOS 14.4; older systems keep
/// the list's menu.)
@available(macOS 14.4, *)
struct LeoSecondaryClickMenu: NSViewRepresentable {
    let menu: AnyView

    func makeNSView(context: Context) -> LeoSecondaryClickMenuView { LeoSecondaryClickMenuView() }

    func updateNSView(_ view: LeoSecondaryClickMenuView, context: Context) {
        view.content = menu
        view.isEnabled = context.environment.isEnabled
    }
}

@available(macOS 14.4, *)
final class LeoSecondaryClickMenuView: NSView {
    var content = AnyView(EmptyView())
    var isEnabled = true
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeMonitor()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            guard let self, let menu = menu(for: event) else { return event }
            NSMenu.popUpContextMenu(menu, with: event, for: self)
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
        return NSHostingMenu(rootView: content)
    }

    private func removeMonitor() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }
}
