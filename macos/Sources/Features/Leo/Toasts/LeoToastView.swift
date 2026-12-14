import LeoKit
import SwiftUI

/// All toast styling lives here: the glass card and the "+N more" capsule
/// (mockup A, glass cards). Layout, ordering and motion belong to
/// `LeoToastStackView`.
struct LeoToastView: View {
    static let cardWidth: CGFloat = 356
    private static let cornerRadius: CGFloat = 14

    let toast: LeoToast
    let onActivate: () -> Void
    let onDismiss: () -> Void
    let onHover: (Bool) -> Void

    @State private var isHovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 12) {
            iconTile
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(Self.agentName(of: toast.title)).font(.system(size: 13, weight: .semibold))
                    if let host = Self.host(of: toast.title) {
                        Text(" · \(host)").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(Self.relativeTime(toast.postedAt, now: context.date))
                            .font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                }
                .lineLimit(1)
                Text(toast.line)
                    .font(.system(size: 13))
                    .foregroundStyle(Self.lineStyle(for: toast.kind))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: Self.cardWidth, alignment: .leading)
        .modifier(LeoToastGlass(shape: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous), isRaised: isHovering))
        .overlay(alignment: .topLeading) { closeButton }
        .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .onTapGesture(perform: onActivate)
        .onHover { hovering in
            isHovering = hovering
            onHover(hovering)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Dismiss", onDismiss)
    }

    private var iconTile: some View {
        let tint = Self.tint(for: toast.kind)
        return Image(systemName: Self.symbol(for: toast.kind))
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(tint.opacity(colorScheme == .dark ? 0.22 : 0.15), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }

    /// × at the card's top-left corner, shown on hover.
    @ViewBuilder private var closeButton: some View {
        if isHovering {
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor)))
            }
            .buttonStyle(.plain)
            .offset(x: -7, y: -7)
            .accessibilityLabel("Dismiss")
            .transition(.opacity)
        }
    }

    // MARK: Content

    static func symbol(for kind: LeoToast.Kind) -> String {
        switch kind {
        case .needsInput: "questionmark.circle"
        case .finished: "checkmark.circle"
        case .errored: "exclamationmark.triangle"
        case .chat: "bubble.left"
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

    /// Needs-input and error lines carry their color; the rest read as text.
    static func lineStyle(for kind: LeoToast.Kind) -> AnyShapeStyle {
        switch kind {
        case .needsInput: AnyShapeStyle(Color.orange)
        case .errored: AnyShapeStyle(Color.red)
        case .finished: AnyShapeStyle(.secondary)
        case .chat: AnyShapeStyle(.primary)
        }
    }

    private static let titleSeparator = " · "

    static func agentName(of title: String) -> String {
        title.range(of: titleSeparator, options: .backwards).map { String(title[..<$0.lowerBound]) } ?? title
    }

    static func host(of title: String) -> String? {
        title.range(of: titleSeparator, options: .backwards).map { String(title[$0.upperBound...]) }
    }

    static func relativeTime(_ date: Date, now: Date) -> String {
        let seconds = max(Int(now.timeIntervalSince(date)), 0)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h"
    }
}

/// The "+N more" capsule under a full stack.
struct LeoToastOverflowView: View {
    let count: Int
    let onActivate: () -> Void

    var body: some View {
        Button(action: onActivate) {
            HStack(spacing: 4) {
                Text("+\(count) more")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .modifier(LeoToastGlass(shape: Capsule(), isRaised: false))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) more notifications")
    }
}

/// Liquid Glass on macOS 26, a material with a hairline edge before it.
private struct LeoToastGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let isRaised: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .shadow(color: .black.opacity(isRaised ? 0.22 : 0.14), radius: isRaised ? 14 : 10, y: 4)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor)))
                .shadow(color: .black.opacity(isRaised ? 0.22 : 0.14), radius: isRaised ? 14 : 10, y: 4)
        }
    }
}
