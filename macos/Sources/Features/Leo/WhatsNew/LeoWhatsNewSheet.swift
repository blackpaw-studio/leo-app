import SwiftUI

/// The What's New sheet, layout B: a compact list of cards over one Done button.
struct LeoWhatsNewSheet: View {
    static let width: CGFloat = 520

    @ObservedObject var model: LeoWhatsNewSheetModel
    let done: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Text(model.title)
                .font(.system(size: 25, weight: .bold))
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 18) {
                ForEach(model.items) { item in LeoWhatsNewCardRow(item: item, model: model) }
            }
            Button("Done", action: done)
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .capsuleButtonShape()
                .controlSize(.large)
                .frame(width: 200)
        }
        .padding(32)
        .frame(width: Self.width)
    }
}

private struct LeoWhatsNewCardRow: View {
    let item: LeoWhatsNewSheetModel.Item
    @ObservedObject var model: LeoWhatsNewSheetModel

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: item.card.symbol)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(Color.accentColor)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.card.title).fontWeight(.semibold)
                Text(item.card.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                actionArea.padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var actionArea: some View {
        switch item.state {
        case .idle:
            if let action = item.card.action {
                Button(action.label) { Task { await model.perform(item.card.id) } }
                    .buttonStyle(.bordered)
                    .capsuleButtonShape()
            }
        case .running:
            ProgressView().controlSize(.small)
        case .done:
            Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .needsPermission:
            VStack(alignment: .leading, spacing: 6) {
                Label("macOS isn't allowing Leo's notifications.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                HStack {
                    Button("Open System Settings…") { model.openSystemSettings() }.buttonStyle(.bordered).capsuleButtonShape()
                    if let action = item.card.action {
                        Button("Try Again") { Task { await model.perform(item.card.id) } }.buttonStyle(.borderless)
                            .accessibilityLabel(action.label)
                    }
                }
            }
        }
    }
}

private extension View {
    /// Capsule-shaped buttons where the OS draws them (macOS 14+); the system shape before that.
    @ViewBuilder func capsuleButtonShape() -> some View {
        if #available(macOS 14, *) { buttonBorderShape(.capsule) } else { self }
    }
}
