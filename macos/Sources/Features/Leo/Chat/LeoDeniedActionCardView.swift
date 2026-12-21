import LeoKit
import SwiftUI

/// The body of a card for an action auto mode blocked: why, and the full tool
/// input in a monospaced, selectable block. The input is exactly what Approve
/// permits, so it is never truncated: a long one scrolls inside its block.
struct LeoDeniedActionCardView: View {
    static let inputMaxHeight: CGFloat = 240
    private static let inputMinHeight: CGFloat = 32

    let card: LeoDeniedActionCard
    @State private var textHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(LeoDeniedActionCard.header, systemImage: "exclamationmark.shield")
                .font(.callout.weight(.semibold))
                .accessibilityIdentifier("chat.denied.header")
            if let reason = card.reason {
                Text(reason).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("chat.denied.reason")
            }
            input
        }
    }

    /// Hugs a short input; a long one scrolls at `inputMaxHeight`. The block's
    /// height follows the measured text, because `ViewThatFits` picks the
    /// scrolling variant when the list row measures the card with a small
    /// vertical proposal.
    private var input: some View {
        ScrollView {
            inputText.background(GeometryReader { Color.clear.preference(key: InputHeightKey.self, value: $0.size.height) })
        }
        .frame(height: min(max(textHeight, Self.inputMinHeight), Self.inputMaxHeight))
        .onPreferenceChange(InputHeightKey.self) { textHeight = $0 }
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)))
        .accessibilityIdentifier("chat.denied.input")
    }

    private var inputText: some View {
        Text(card.input)
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
    }
}

private struct InputHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
