import AppKit
import SwiftUI
import LeoKit

/// One live dispatch under its agent row: indented by depth (no tree
/// guides; the indent alone shows the hierarchy), dimmed and
/// inert with its agent rows when disconnected. Informational (no tag,
/// never selected) unless the daemon can attach to it (B-266): then
/// `click` is set, the list tags it, and a click opens it.
struct LeoDispatchRowView: View {
    static let rowHeight = LeoDispatchRowMetrics.rowHeight
    static let glyphSize: CGFloat = 12

    let node: LeoDispatchNode
    /// The machine the dispatch runs on, for its browser's globe; nil shows none.
    var host: LeoHostID?
    /// Set only for a clickable row: the click's modifiers and count.
    var click: ((NSEvent.ModifierFlags, Int) -> Void)?
    /// False for a row that is clicked but never selected (B-271).
    var isSelectable = true
    /// Set only when the dispatch has children: shows a disclosure control
    /// (outside the row's click area) that calls `toggle`.
    var disclosure: Disclosure?
    /// Whether this is the last visible row of its agent's dispatches: it
    /// grows by `LeoDispatchRowMetrics.groupGap`, below its content.
    var endsGroup = false
    /// Whether this row is the list's selection: its tinted parts go white.
    var isSelected = false
    /// The indent of a top-level dispatch: the sidebar's sits on its agent's
    /// name column.
    var baseIndent = LeoAgentRowMetrics.nameColumnInset

    struct Disclosure {
        let isCollapsed: Bool
        let toggle: () -> Void
    }

    var body: some View {
        let presentation = LeoDispatchRowPresentation(node, baseIndent: baseIndent)
        HStack(spacing: 6) {
            label(presentation)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(presentation.accessibilityLabel)
                .modifier(Interaction(click: click, isSelectable: isSelectable, id: node.id))
            if let disclosure { disclosureButton(disclosure) }
            trailingStatus
                .modifier(Interaction(click: click, isSelectable: isSelectable, id: node.id))
        }
        .padding(.leading, presentation.indent)
        .frame(height: Self.rowHeight)
        .modifier(GroupEnd(endsGroup: endsGroup))
        .help(presentation.help)
    }

    /// The content stays where the other rows hold theirs (centred in the
    /// 24pt floor); the extra height goes below it.
    private struct GroupEnd: ViewModifier {
        let endsGroup: Bool

        @ViewBuilder func body(content: Content) -> some View {
            if endsGroup {
                content
                    .padding(.top, (LeoDispatchRowMetrics.pitch - LeoDispatchRowMetrics.rowHeight) / 2)
                    .frame(height: LeoDispatchRowMetrics.pitch + LeoDispatchRowMetrics.groupGap, alignment: .top)
            } else {
                content
            }
        }
    }

    private func label(_ presentation: LeoDispatchRowPresentation) -> some View {
        HStack(spacing: 6) {
            Image(systemName: presentation.roleGlyph)
                .font(.system(size: Self.glyphSize))
                .foregroundStyle(presentation.glyphInk.style(isSelected: isSelected))
                .frame(width: Self.glyphSize + 2)
            Text(presentation.title)
                .font(.callout)
                .foregroundStyle(presentation.titleInk.style(isSelected: isSelected))
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            Spacer(minLength: 4)
            if let host { LeoAgentBrowserBadge(host: host, agent: "", dispatchID: node.id, isSelected: isSelected) }
        }
    }

    /// Re-read once a minute, the resolution the text has.
    private var trailingStatus: some View {
        TimelineView(.everyMinute) { context in
            LeoDispatchStatusView(status: LeoDispatchRowPresentation(node, now: context.date).status, isSelected: isSelected)
        }
    }

    private func disclosureButton(_ disclosure: Disclosure) -> some View {
        Button(action: disclosure.toggle) {
            Image(systemName: disclosure.isCollapsed ? "chevron.right" : "chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(disclosure.isCollapsed ? "Show nested dispatches" : "Hide nested dispatches")
        .leoSelectionDisabled()
    }

    /// A selectable row takes the same whole-row click catcher as an
    /// agent row; the rest stay out of selection.
    private struct Interaction: ViewModifier {
        let click: ((NSEvent.ModifierFlags, Int) -> Void)?
        let isSelectable: Bool
        let id: String

        func body(content: Content) -> some View {
            if let click, isSelectable {
                clickable(content, click)
            } else if let click {
                clickable(content, click).leoSelectionDisabled()
            } else {
                content.leoSelectionDisabled()
            }
        }

        private func clickable(_ content: Content, _ click: @escaping (NSEvent.ModifierFlags, Int) -> Void) -> some View {
            content
                .contentShape(Rectangle())
                .background(LeoRowClickCatcher(identity: id, onClick: click).accessibilityHidden(true))
                .accessibilityAddTraits(.isButton)
        }
    }
}

extension View {
    /// Keeps arrow keys and clicks off the row where the OS supports it;
    /// on macOS 13 the missing tag alone keeps it unselectable.
    @ViewBuilder func leoSelectionDisabled() -> some View {
        if #available(macOS 14, *) {
            selectionDisabled()
        } else {
            self
        }
    }
}
