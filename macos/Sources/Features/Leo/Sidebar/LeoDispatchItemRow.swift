import AppKit
import SwiftUI
import LeoKit

/// One of an agent's dispatches with its click, its disclosure and whether it
/// can be opened: the same row in the sidebar's list and in the grid's popover.
struct LeoDispatchItemRow: View {
    let item: LeoDispatchRowItem
    let row: LeoAgentRow
    @ObservedObject var model: LeoSidebarModel
    let windowID: LeoWindowID
    /// Drawn as the selection; only a row that can be selected shows it.
    var isHighlighted = false
    var endsGroup = false
    var baseIndent = LeoAgentRowMetrics.nameColumnInset
    /// A click opened the dispatch, or brought it forward.
    var opened: () -> Void = {}

    private var ref: LeoDispatchRef { LeoDispatchRef(host: row.host, id: item.id) }

    var body: some View {
        if model.isDispatchSelectable(item.node.dispatch, host: row.host) {
            LeoDispatchRowView(
                node: item.node, host: row.host, click: click, disclosure: disclosure, endsGroup: endsGroup,
                isSelected: isHighlighted, baseIndent: baseIndent
            )
        } else if model.isDispatchClickable(item.node.dispatch, host: row.host) {
            // Viewed in its caller's own tmux session (B-271): a click brings
            // that window forward and goes to the caller; never selected.
            LeoDispatchRowView(
                node: item.node, host: row.host, click: click, isSelectable: false, disclosure: disclosure,
                endsGroup: endsGroup, baseIndent: baseIndent
            )
        } else {
            LeoDispatchRowView(
                node: item.node, host: row.host, disclosure: disclosure, endsGroup: endsGroup, baseIndent: baseIndent
            )
        }
    }

    private var click: (NSEvent.ModifierFlags, Int) -> Void {
        { modifierFlags, clickCount in
            if model.dispatchClicked(ref, modifierFlags: modifierFlags, clickCount: clickCount, from: windowID) { opened() }
        }
    }

    private var disclosure: LeoDispatchRowView.Disclosure? {
        guard item.hasChildren else { return nil }
        return LeoDispatchRowView.Disclosure(isCollapsed: item.isCollapsed) { model.toggleDispatchCollapsed(ref) }
    }
}
