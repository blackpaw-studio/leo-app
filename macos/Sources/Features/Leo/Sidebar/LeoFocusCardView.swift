import SwiftUI
import LeoKit

enum LeoFocusCardMetrics {
    static let glyphSize: CGFloat = 34
    static let glyphCornerRadius: CGFloat = 10
    static let cornerRadius: CGFloat = 11
    static let padding: CGFloat = 10
    /// The detail's lines, always reserved so a state change never resizes the card.
    static let detailLines = 2
    static let barHeight: CGFloat = 3
    /// Room between the card and the helper tiles under it.
    static let gap: CGFloat = 8
}

/// A Focus section's card: the focus agent's glyph, name and state, a
/// three-line detail and the task bar. Styling only; the focus agent comes from
/// `LeoSectionFocus.split`. Clicks, selection and the context menu come from
/// `LeoAgentRowView`, which wraps it.
struct LeoFocusCardView: View {
    let row: LeoAgentRow
    let error: String?
    let isSelected: Bool
    let unreadCount: Int
    var dispatchCount: LeoDispatchCount?

    var body: some View {
        let card = LeoAgentTilePresentation(row: row, error: error)
        let presentation = LeoAgentRowPresentation(row: row, error: error)
        let accent = card.accent?.swiftUIColor ?? Color.secondary
        let shape = RoundedRectangle(cornerRadius: LeoFocusCardMetrics.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                LeoAgentGlyphView(glyph: card.glyph, emojiFont: .system(size: 20), initialsFont: .system(size: 12, weight: .bold, design: .rounded))
                    .frame(width: LeoFocusCardMetrics.glyphSize, height: LeoFocusCardMetrics.glyphSize)
                    .background(
                        RoundedRectangle(cornerRadius: LeoFocusCardMetrics.glyphCornerRadius, style: .continuous)
                            .fill(accent.opacity(LeoAgentTileMetrics.accentFillOpacity))
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.displayName).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    HStack(spacing: 3) {
                        // With both badges in a narrow sidebar the word
                        // matters more than the symbol.
                        ViewThatFits(in: .horizontal) {
                            stateLine(presentation, showsSymbol: true)
                            stateLine(presentation, showsSymbol: false)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        LeoDispatchCountBadge(count: dispatchCount)
                        LeoUnreadCountBadge(count: unreadCount)
                    }
                }
            }
            Text(presentation.detail.text)
                .font(.system(size: 12))
                .foregroundStyle(presentation.detailInk.style(isSelected: false))
                .lineLimit(LeoFocusCardMetrics.detailLines, reservesSpace: true)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            taskBar(presentation)
        }
        .padding(LeoFocusCardMetrics.padding)
        .opacity(card.isDimmed ? 0.6 : 1)
        .background(shape.fill(Color.primary.opacity(0.06)))
        .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 0.5))
        .contentShape(Rectangle())
        .help(dispatchCount?.badge == nil ? card.help : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LeoAgentAccessibility.label(name: row.displayName, isFocus: true))
        .accessibilityValue(LeoAgentAccessibility.value(row: row, error: error, unreadCount: unreadCount, dispatches: dispatchCount))
    }

    private func stateLine(_ presentation: LeoAgentRowPresentation, showsSymbol: Bool) -> some View {
        HStack(spacing: 3) {
            if showsSymbol {
                Image(systemName: presentation.state.symbolName)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 10))
            }
            Text(presentation.state.trailingWord ?? presentation.state.accessibilityLabel)
                .font(.system(size: 11))
                .lineLimit(1)
                // A legacy scroller takes a few more points from the card.
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(presentation.state.symbolInk.style(isSelected: false))
    }

    /// The task's progress as a thin bar; a quiet card keeps the space blank so
    /// it never changes height as a task starts or ends.
    @ViewBuilder private func taskBar(_ presentation: LeoAgentRowPresentation) -> some View {
        let fraction = Self.fraction(presentation.taskIndicator)
        RoundedRectangle(cornerRadius: LeoFocusCardMetrics.barHeight / 2)
            .fill(Color.primary.opacity(fraction == nil ? 0 : 0.1))
            .frame(height: LeoFocusCardMetrics.barHeight)
            .overlay(alignment: .leading) {
                if let fraction {
                    GeometryReader { proxy in
                        Capsule().fill(Color(nsColor: .systemBlue)).frame(width: proxy.size.width * fraction)
                    }
                }
            }
            .accessibilityHidden(true)
    }

    /// The bar's fill, 0...1; nil draws none (no task, an indeterminate one, a failure).
    static func fraction(_ indicator: LeoTaskIndicator?) -> Double? {
        switch indicator {
        case .progress(let fraction?), .stalled(let fraction?): min(max(fraction, 0), 1)
        default: nil
        }
    }
}
