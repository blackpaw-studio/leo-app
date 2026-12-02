import SwiftUI

/// A section header's collapse toggle. A header that drags isn't a SwiftUI
/// `Button`: its presses are `LeoSidebarDragController`'s, and a click
/// toggles through the drag handle. A `Button` there would toggle a second
/// time, because SwiftUI still ends its press even though the controller
/// swallowed the events, and the header would never change. It still reads
/// to VoiceOver as a button that does `action`. A header that doesn't drag
/// stays a plain `Button`.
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
        } else {
            Button(action: action) { label.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
    }
}
