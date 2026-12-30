import SwiftUI

/// The sidebar header's ‹ and ›. Alone in observing the history, so a change
/// never redraws the list.
struct LeoHistoryButtonsView: View {
    @ObservedObject var history: LeoWindowHistory
    let go: (LeoNavigationHistory.Direction) -> Void

    var body: some View {
        HStack(spacing: LeoSidebarChromeMetrics.headerButtonSpacing) {
            button(.back, history.buttons.back)
                .leoSidebarHeaderFrame(.back)
            button(.forward, history.buttons.forward)
                .leoSidebarHeaderFrame(.forward)
        }
    }

    private func button(_ direction: LeoNavigationHistory.Direction, _ destination: LeoHistoryDestination?) -> some View {
        let label = LeoHistoryLabel.text(direction, to: destination?.title)
        return Button {
            go(direction)
        } label: {
            Image(systemName: direction == .back ? "chevron.left" : "chevron.right")
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
        .disabled(destination == nil)
    }
}

/// What a button says: "Back to olympus (⌃⌘[)", or "Back (⌃⌘[)" dimmed.
enum LeoHistoryLabel {
    static func text(_ direction: LeoNavigationHistory.Direction, to title: String?) -> String {
        let (name, key) = switch direction {
        case .back: ("Back", "⌃⌘[")
        case .forward: ("Forward", "⌃⌘]")
        }
        return title.map { "\(name) to \($0) (\(key))" } ?? "\(name) (\(key))"
    }
}
