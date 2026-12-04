import SwiftUI

/// Draws `LeoMenuNode`s as SwiftUI menu content (B-512): a list row's
/// `.contextMenu` and, on macOS 14.4+, a tile's `NSHostingMenu`. `nodes` is
/// read when the menu's body is built, so the menu reflects the row as it is
/// when opened.
struct LeoMenuNodesView: View {
    let nodes: () -> [LeoMenuNode]

    var body: some View { LeoMenuNodeListView(nodes: nodes()) }
}

/// A recursive struct: a submenu's items are another list.
private struct LeoMenuNodeListView: View {
    let nodes: [LeoMenuNode]

    var body: some View {
        // Menus are rebuilt on every open, so identity by offset is enough.
        ForEach(Array(nodes.enumerated()), id: \.offset) { _, node in
            LeoMenuNodeView(node: node)
        }
    }
}

private struct LeoMenuNodeView: View {
    let node: LeoMenuNode

    var body: some View {
        switch node {
        case .action(let title, let isEnabled, let checked, let symbol, let help, let isDestructive, let perform):
            action(title: title, checked: checked, symbol: symbol, isDestructive: isDestructive, perform: perform)
                .disabled(!isEnabled)
                .help(help ?? "")
        case .submenu(let title, let isEnabled, let items):
            Menu(title) { LeoMenuNodeListView(nodes: items) }.disabled(!isEnabled)
        case .label(let title):
            Text(title)
        case .separator:
            Divider()
        }
    }

    @ViewBuilder private func action(
        title: String, checked: Bool?, symbol: String?, isDestructive: Bool, perform: @escaping () -> Void
    ) -> some View {
        if let checked {
            Toggle(title, isOn: Binding(get: { checked }, set: { _ in perform() }))
        } else if let symbol {
            Button(role: isDestructive ? .destructive : nil, action: perform) { Label(title, systemImage: symbol) }
        } else {
            Button(title, role: isDestructive ? .destructive : nil, action: perform)
        }
    }
}
