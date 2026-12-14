import LeoKit
import SwiftUI

/// All toast styling lives here: the card and the "+N more" row. Layout,
/// ordering and motion belong to `LeoToastStackView`.
struct LeoToastView: View {
    let toast: LeoToast
    let onActivate: () -> Void
    let onDismiss: () -> Void
    let onHover: (Bool) -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: Self.symbol(for: toast.kind))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Self.tint(for: toast.kind))
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(toast.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(Self.relativeTime(toast.postedAt, now: context.date))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(toast.line)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(isHovering ? 1 : 0.5)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: LeoToastStackView.width, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture(perform: onActivate)
        .onHover { hovering in
            isHovering = hovering
            onHover(hovering)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    static func symbol(for kind: LeoToast.Kind) -> String {
        switch kind {
        case .needsInput: "exclamationmark.bubble.fill"
        case .finished: "checkmark.circle.fill"
        case .errored: "xmark.octagon.fill"
        case .chat: "bubble.left.fill"
        }
    }

    static func tint(for kind: LeoToast.Kind) -> Color {
        switch kind {
        case .needsInput: .orange
        case .finished: .green
        case .errored: .red
        case .chat: .blue
        }
    }

    static func relativeTime(_ date: Date, now: Date) -> String {
        let seconds = max(Int(now.timeIntervalSince(date)), 0)
        if seconds < 5 { return "now" }
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h"
    }
}

/// The "+N more" row under a full stack.
struct LeoToastOverflowView: View {
    let count: Int
    let onActivate: () -> Void

    var body: some View {
        Button(action: onActivate) {
            Text("+\(count) more")
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) more notifications")
    }
}
