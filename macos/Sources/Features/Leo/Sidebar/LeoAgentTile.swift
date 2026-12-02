import SwiftUI
import LeoKit

enum LeoAgentTileMetrics {
    static let size: CGFloat = 40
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

    var body: some View {
        let tile = LeoAgentTilePresentation(row: row, error: error)
        let accent = tile.accent?.swiftUIColor ?? Color.secondary
        let shape = RoundedRectangle(cornerRadius: LeoAgentTileMetrics.cornerRadius, style: .continuous)
        glyph(tile.glyph)
            .frame(width: LeoAgentTileMetrics.size, height: LeoAgentTileMetrics.size)
            .background(shape.fill(accent.opacity(LeoAgentTileMetrics.accentFillOpacity)))
            .overlay(shape.strokeBorder(isSelected ? Color.accentColor : accent.opacity(tile.accent == nil ? 0.25 : 0.7), lineWidth: isSelected ? 2 : 1))
            .opacity(tile.isDimmed ? LeoAgentTileMetrics.dimmedOpacity : 1)
            .overlay(alignment: .bottomTrailing) { dot(tile.dot).offset(x: 3, y: 3) }
            .overlay(alignment: .topTrailing) { badge(tile.badge).offset(x: 5, y: -5) }
            .contentShape(Rectangle())
            .help(tile.help)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tile.accessibilityLabel)
    }

    @ViewBuilder private func glyph(_ glyph: LeoAgentTilePresentation.Glyph) -> some View {
        switch glyph {
        case .emoji(let emoji): Text(emoji).font(.title2).lineLimit(1)
        case .initials(let initials): Text(initials).font(.system(.callout, design: .rounded).weight(.semibold)).foregroundStyle(.secondary)
        }
    }

    private func dot(_ dot: LeoAgentTilePresentation.Dot) -> some View {
        Circle()
            .fill(dotColor(dot))
            .frame(width: LeoAgentTileMetrics.dotSize, height: LeoAgentTileMetrics.dotSize)
            .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
    }

    private func dotColor(_ dot: LeoAgentTilePresentation.Dot) -> Color {
        switch dot {
        case .running: Color(nsColor: .systemGreen)
        case .working: Color(nsColor: .systemBlue)
        case .stopped: Color(nsColor: .systemGray)
        }
    }

    @ViewBuilder private func badge(_ badge: LeoAgentTilePresentation.Badge?) -> some View {
        if unreadCount > 0 {
            LeoUnreadCountBadge(count: unreadCount)
        } else if let badge {
            Circle()
                .fill(badgeColor(badge))
                .frame(width: LeoAgentTileMetrics.dotSize + 2, height: LeoAgentTileMetrics.dotSize + 2)
                .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
        }
    }

    private func badgeColor(_ badge: LeoAgentTilePresentation.Badge) -> Color {
        switch badge {
        case .needsInput: Color(nsColor: .systemOrange)
        case .error: Color(nsColor: .systemRed)
        case .finished: Color(nsColor: .systemBlue)
        }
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
