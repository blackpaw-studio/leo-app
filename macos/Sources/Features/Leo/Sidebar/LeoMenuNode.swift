import AppKit

/// A context menu as plain data (B-512): the one source of an agent's menu.
/// `LeoMenuNodesView` draws it in SwiftUI (list rows, and tiles through
/// `NSHostingMenu` on macOS 14.4+); `makeMenu` draws it as an `NSMenu` where
/// `NSHostingMenu` doesn't exist (13.0–14.3).
indirect enum LeoMenuNode {
    /// A command. `checked` nil is a plain button; non-nil is a toggle that is
    /// checked when true. `isDestructive` draws red where the system can (the
    /// SwiftUI renderer; AppKit menu items have no such style before 14.4).
    case action(
        title: String, isEnabled: Bool = true, checked: Bool? = nil, symbol: String? = nil, help: String? = nil,
        isDestructive: Bool = false, perform: () -> Void = {})
    case submenu(title: String, isEnabled: Bool = true, items: [LeoMenuNode])
    /// A greyed-out line of text, like a SwiftUI `Text` in a menu.
    case label(String)
    case separator

    /// The AppKit menu for `nodes`. Items hold their action through a retained
    /// target, so the menu owns everything it needs.
    @MainActor static func makeMenu(_ nodes: [LeoMenuNode]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for node in nodes { menu.addItem(node.menuItem()) }
        return menu
    }

    @MainActor private func menuItem() -> NSMenuItem {
        switch self {
        case .separator:
            return .separator()
        case .label(let title):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            return item
        case .action(let title, let isEnabled, let checked, let symbol, let help, _, let perform):
            let item = NSMenuItem(title: title, action: #selector(LeoMenuActionTarget.run), keyEquivalent: "")
            let target = LeoMenuActionTarget(perform)
            item.target = target
            item.representedObject = target
            item.isEnabled = isEnabled
            item.state = checked == true ? .on : .off
            item.toolTip = help
            item.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            return item
        case .submenu(let title, let isEnabled, let items):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = Self.makeMenu(items)
            item.isEnabled = isEnabled
            return item
        }
    }
}

private final class LeoMenuActionTarget: NSObject {
    private let perform: () -> Void
    init(_ perform: @escaping () -> Void) { self.perform = perform }
    @objc func run() { perform() }
}
