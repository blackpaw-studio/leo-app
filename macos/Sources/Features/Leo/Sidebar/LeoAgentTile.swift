import SwiftUI
import LeoKit

enum LeoAgentTileMetrics {
    static let size: CGFloat = 40
    /// A Focus section's helper tiles.
    static let helperSize: CGFloat = 32
    static let helperSpacing: CGFloat = 7
    static let spacing: CGFloat = 8
    static let cornerRadius: CGFloat = 10
    static let dotSize: CGFloat = 9
    static let dimmedOpacity = 0.5
    static let accentFillOpacity = 0.16
    /// Vertical room around a line of tiles inside its list row.
    static let verticalInset: CGFloat = 4
}

/// One agent as a compact tile: its emoji (initials without one) on a
/// rounded square tinted with the agent's color, a status dot, and an
/// attention or unread badge. Styling only; `LeoAgentTilePresentation` decides
/// what it shows. Clicks, selection and the context menu come from
/// `LeoAgentRowView`, which wraps it.
struct LeoAgentTileView: View {
    let row: LeoAgentRow
    let error: String?
    let isSelected: Bool
    let unreadCount: Int
    /// The tile's side: a Focus section's helpers are smaller than a tiles section's.
    var size = LeoAgentTileMetrics.size
    var dispatchCount: LeoDispatchCount?

    var body: some View {
        let tile = LeoAgentTilePresentation(row: row, error: error)
        let accent = tile.accent?.swiftUIColor ?? Color.secondary
        let shape = RoundedRectangle(cornerRadius: LeoAgentTileMetrics.cornerRadius, style: .continuous)
        LeoAgentGlyphView(glyph: tile.glyph, emojiFont: size < LeoAgentTileMetrics.size ? .title3 : .title2)
            .frame(width: size, height: size)
            .background(shape.fill(accent.opacity(LeoAgentTileMetrics.accentFillOpacity)))
            .overlay(shape.strokeBorder(isSelected ? Color.accentColor : accent.opacity(tile.accent == nil ? 0.25 : 0.7), lineWidth: isSelected ? 2 : 1))
            .opacity(tile.isDimmed ? LeoAgentTileMetrics.dimmedOpacity : 1)
            .overlay(alignment: .bottomTrailing) { LeoAgentStatusDotView(color: LeoAgentTileColors.dot(tile.dot)).offset(x: 3, y: 3) }
            .overlay(alignment: .topTrailing) { LeoAgentBadgeView(badge: tile.badge, unreadCount: unreadCount).offset(x: 5, y: -5) }
            .overlay(alignment: .bottomLeading) { LeoDispatchCountBadge(count: dispatchCount).offset(x: -3, y: 4) }
            .contentShape(Rectangle())
            .help(dispatchCount?.badge == nil ? tile.help : "")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LeoAgentAccessibility.label(name: row.displayName))
            .accessibilityValue(LeoAgentAccessibility.value(row: row, error: error, unreadCount: unreadCount, dispatches: dispatchCount))
    }
}

/// Lays tiles out left to right and wraps to the width it is given.
struct LeoTileFlowLayout: Layout {
    var tileSize = LeoAgentTileMetrics.size
    var spacing = LeoAgentTileMetrics.spacing

    /// How many tiles fit a line of `width` (at least one).
    static func columns(width: CGFloat, tile: CGFloat, spacing: CGFloat) -> Int {
        guard width.isFinite, width > 0 else { return 1 }
        return max(1, Int(((width + spacing) / (tile + spacing)).rounded(.down)))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? CGFloat(subviews.count) * (tileSize + spacing)
        let columns = Self.columns(width: width, tile: tileSize, spacing: spacing)
        let lines = (subviews.count + columns - 1) / columns
        let height = lines == 0 ? 0 : CGFloat(lines) * tileSize + CGFloat(lines - 1) * spacing
        return CGSize(width: width.isFinite ? width : 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = Self.columns(width: bounds.width, tile: tileSize, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            let origin = CGPoint(
                x: bounds.minX + CGFloat(index % columns) * (tileSize + spacing),
                y: bounds.minY + CGFloat(index / columns) * (tileSize + spacing)
            )
            subview.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(width: tileSize, height: tileSize))
        }
    }
}
