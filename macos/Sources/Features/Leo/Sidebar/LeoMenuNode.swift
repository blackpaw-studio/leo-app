import AppKit

/// A context menu as plain data, for systems without `NSHostingMenu`
/// (macOS 13.0–14.3, B-512). The agent's SwiftUI menu is the source of truth
/// where it exists; this mirrors it item for item.
indirect enum LeoMenuNode {
    case action(title: String, isEnabled: Bool = true, isChecked: Bool = false, symbol: String? = nil, perform: () -> Void = {})
    case submenu(title: String, isEnabled: Bool = true, items: [LeoMenuNode])
    case separator

    /// A greyed-out line of text, like a SwiftUI `Text` in a menu.
    static func label(_ title: String) -> LeoMenuNode { .action(title: title, isEnabled: false) }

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
        case .action(let title, let isEnabled, let isChecked, let symbol, let perform):
            let item = NSMenuItem(title: title, action: #selector(LeoMenuActionTarget.run), keyEquivalent: "")
            let target = LeoMenuActionTarget(perform)
            item.target = target
            item.representedObject = target
            item.isEnabled = isEnabled
            item.state = isChecked ? .on : .off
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
