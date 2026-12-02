import SwiftUI

/// A section header's collapse toggle. A header that drags isn't a SwiftUI
/// `Button`: its presses are `LeoSidebarDragController`'s, and a click
/// toggles through the drag handle. A `Button` there would toggle a second
/// time, because SwiftUI still ends its press even though the controller
/// swallowed the events, and the header would never change. It still reads
/// to VoiceOver as a button that does `action`, and under Full Keyboard
/// Access Tab reaches it and Space or Return does `action`, as a button's
/// would. A header that doesn't drag stays a plain `Button`.
struct LeoSidebarHeaderButton<Label: View>: View {
    let action: () -> Void
    /// What dragging the header moves; nil for a header that doesn't move.
    let dragSource: LeoSidebarDragSource?
    @ViewBuilder let label: Label

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        if let dragSource {
            label
                .contentShape(Rectangle())
                .background {
                    LeoSidebarDragHandle(source: dragSource, click: { _, _ in action() })
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { if isEnabled { action() } }
                .modifier(LeoSidebarHeaderKeyboard(action: { if isEnabled { action() } }))
        } else {
            Button(action: action) { label.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
    }
}

/// Focusable as a button is: only under Full Keyboard Access, so a click
/// never takes the keyboard from the list. Space and Return press it.
private struct LeoSidebarHeaderKeyboard: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content
                .focusable(interactions: .activate)
                .onKeyPress(keys: [.space, .return]) { _ in
                    action()
                    return .handled
                }
        } else {
            content
        }
    }
}
