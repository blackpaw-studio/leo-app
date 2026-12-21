import LeoKit
import SwiftUI

/// The body of a card for an action auto mode blocked: why, and the full tool
/// input in a monospaced, selectable block. The input is exactly what Approve
/// permits, so it is never truncated: a long one scrolls inside its block.
struct LeoDeniedActionCardView: View {
    static let inputMaxHeight: CGFloat = 240

    let card: LeoDeniedActionCard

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

    /// Hugs a short input; a long one scrolls at `inputMaxHeight`.
    private var input: some View {
        ViewThatFits(in: .vertical) {
            inputText
            ScrollView { inputText }.frame(height: Self.inputMaxHeight)
        }
        .frame(maxHeight: Self.inputMaxHeight)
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
