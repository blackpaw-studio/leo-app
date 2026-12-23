import SwiftUI
import LeoKit

enum LeoAgentChipMetrics {
    static let height: CGFloat = 26
    static let spacing: CGFloat = 5
    /// The narrowest a chip gets before the grid drops a column: wide enough
    /// to keep about eight characters of name beside the glyph and dot (the
    /// point of a chip over a tile). Measured against the real sidebar: a list
    /// row is 151 pt wide in a 220 pt sidebar and 232 pt in a 300 pt one, so
    /// this is one column at 220 pt, two from about 245 pt and three from
    /// about 330 pt. (The spec's "2 at 200, 3 at 300" counts the pane width,
    /// not the row; at 73 pt a chip shows three letters.)
    static let minWidth: CGFloat = 84
    static let cornerRadius: CGFloat = 8
    static let glyphSize: CGFloat = 19
    static let glyphCornerRadius: CGFloat = 6
    static let dotSize: CGFloat = 7
    /// Room around the grid inside its list row.
    static let verticalInset: CGFloat = 3
    /// What the sidebar spends on its own chrome around a list row's content
    /// (window padding, the list's cell padding and its scroller), measured in
    /// the running app, for a test that speaks in sidebar widths.
    static let sidebarChrome: CGFloat = 69

    static func rowWidth(forSidebar width: CGFloat) -> CGFloat { width - sidebarChrome }
}

/// One agent as a pill: its glyph (emoji, or initials) on a tinted square, the
/// name, then the unread count, or else a status dot. Styling only;
/// `LeoAgentTilePresentation` decides what it shows. Clicks, selection and the
/// context menu come from `LeoAgentRowView`, which wraps it.
struct LeoAgentChipView: View {
    let row: LeoAgentRow
    let error: String?
    let isSelected: Bool
    let unreadCount: Int
    var dispatchCount: LeoDispatchCount?

    var body: some View {
        let chip = LeoAgentTilePresentation(row: row, error: error)
        let accent = chip.accent?.swiftUIColor ?? Color.secondary
        let shape = RoundedRectangle(cornerRadius: LeoAgentChipMetrics.cornerRadius, style: .continuous)
        HStack(spacing: 5) {
            LeoAgentGlyphView(
                glyph: chip.glyph, emojiFont: .system(size: 12),
                initialsFont: .system(size: 9, weight: .bold, design: .rounded)
            )
            .frame(width: LeoAgentChipMetrics.glyphSize, height: LeoAgentChipMetrics.glyphSize)
            .background(
                RoundedRectangle(cornerRadius: LeoAgentChipMetrics.glyphCornerRadius, style: .continuous)
                    .fill(accent.opacity(LeoAgentTileMetrics.accentFillOpacity))
            )
            Text(row.displayName)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            LeoDispatchCountBadge(count: dispatchCount)
            end(chip)
        }
        .opacity(chip.isDimmed ? LeoAgentTileMetrics.dimmedOpacity : 1)
        .padding(.leading, 4)
        .padding(.trailing, 7)
        .frame(height: LeoAgentChipMetrics.height)
        .background(shape.fill(Color.primary.opacity(0.06)))
        .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 0.5))
        .contentShape(Rectangle())
        .help(dispatchCount?.badge == nil ? chip.help : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LeoAgentAccessibility.label(name: row.displayName))
        .accessibilityValue(LeoAgentAccessibility.value(row: row, error: error, unreadCount: unreadCount, dispatches: dispatchCount))
    }

    /// The unread count if there is one, else the attention color or the status dot.
    @ViewBuilder private func end(_ chip: LeoAgentTilePresentation) -> some View {
        if unreadCount > 0 {
            LeoUnreadCountBadge(count: unreadCount)
        } else {
            LeoAgentStatusDotView(
                color: chip.badge.map(LeoAgentTileColors.badge) ?? LeoAgentTileColors.dot(chip.dot),
                size: LeoAgentChipMetrics.dotSize, ring: 0
            )
        }
    }
}

/// Lays chips out in equal-width columns and wraps to the width it is given.
struct LeoChipFlowLayout: Layout {
    var minChip = LeoAgentChipMetrics.minWidth
    var spacing = LeoAgentChipMetrics.spacing
    var height = LeoAgentChipMetrics.height

    /// How many chips fit a line of `width` (at least one).
    static func columns(width: CGFloat, minChip: CGFloat, spacing: CGFloat) -> Int {
        guard width.isFinite, width > 0 else { return 1 }
        return max(1, Int(((width + spacing) / (minChip + spacing)).rounded(.down)))
    }

    /// One chip's width per column, filling `width` exactly; never more
    /// columns than `count` chips.
    static func columnWidths(width: CGFloat, count: Int, minChip: CGFloat, spacing: CGFloat) -> [CGFloat] {
        let n = max(1, min(count, columns(width: width, minChip: minChip, spacing: spacing)))
        let usable = width.isFinite ? width : minChip
        let each = max(0, (usable - CGFloat(n - 1) * spacing) / CGFloat(n))
        return Array(repeating: each, count: n)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? CGFloat(subviews.count) * (minChip + spacing)
        let columns = Self.columnWidths(width: width, count: subviews.count, minChip: minChip, spacing: spacing).count
        let lines = (subviews.count + columns - 1) / columns
        let total = lines == 0 ? 0 : CGFloat(lines) * height + CGFloat(lines - 1) * spacing
        return CGSize(width: width.isFinite ? width : 0, height: total)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = Self.columnWidths(width: bounds.width, count: subviews.count, minChip: minChip, spacing: spacing)
        let columns = widths.count
        for (index, subview) in subviews.enumerated() {
            let origin = CGPoint(
                x: bounds.minX + CGFloat(index % columns) * (widths[0] + spacing),
                y: bounds.minY + CGFloat(index / columns) * (height + spacing)
            )
            subview.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(width: widths[0], height: height))
        }
    }
}
