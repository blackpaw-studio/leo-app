import SwiftUI
import LeoKit

/// The glyph, status dot and attention badge a tile, a chip and a focus card
/// share. Styling only: `LeoAgentTilePresentation` decides what they show.
enum LeoAgentTileColors {
    static func dot(_ dot: LeoAgentTilePresentation.Dot) -> Color {
        switch dot {
        case .running: Color(nsColor: .systemGreen)
        case .working: Color(nsColor: .systemBlue)
        case .stopped: Color(nsColor: .systemGray)
        }
    }

    static func badge(_ badge: LeoAgentTilePresentation.Badge) -> Color {
        switch badge {
        case .needsInput: Color(nsColor: .systemOrange)
        case .error: Color(nsColor: .systemRed)
        }
    }
}

/// An agent's emoji, or its initials when it has none.
struct LeoAgentGlyphView: View {
    let glyph: LeoAgentTilePresentation.Glyph
    var emojiFont: Font = .title2
    var initialsFont: Font = .system(.callout, design: .rounded).weight(.semibold)

    var body: some View {
        switch glyph {
        case .emoji(let emoji): Text(emoji).font(emojiFont).lineLimit(1)
        case .initials(let initials): Text(initials).font(initialsFont).foregroundStyle(.secondary)
        }
    }
}

/// The status dot ringed in the window's background so it reads on any fill.
struct LeoAgentStatusDotView: View {
    let color: Color
    var size = LeoAgentTileMetrics.dotSize
    var ring: CGFloat = 1.5

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: ring))
    }
}

/// The unread count, else the needs-input or error dot.
struct LeoAgentBadgeView: View {
    let badge: LeoAgentTilePresentation.Badge?
    let unreadCount: Int

    var body: some View {
        if unreadCount > 0 {
            LeoUnreadCountBadge(count: unreadCount)
        } else if let badge {
            LeoAgentStatusDotView(color: LeoAgentTileColors.badge(badge), size: LeoAgentTileMetrics.dotSize + 2)
        }
    }
}
