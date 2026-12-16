import LeoKit
import SwiftUI

/// What the chat pane draws over its top edge for the live terminal strip.
struct LeoChatStrip {
    /// The strip with the terminal's last rows, or the small "Live" pill that
    /// brings a hidden strip back.
    enum Kind: Equatable {
        case strip
        case pill
    }

    let kind: Kind
    let agent: LeoAgentID
    let feed: LeoTerminalStripFeed
    /// A click on the strip: show the agent's terminal.
    let showTerminal: () -> Void
    /// The hide chevron.
    let hide: () -> Void
    /// A click on the pill.
    let reveal: () -> Void

    /// How far the chat's content is pushed down so no message hides under it.
    var topInset: CGFloat {
        switch kind {
        case .strip: LeoChatTerminalStrip.inset
        case .pill: LeoChatLivePill.inset
        }
    }
}

/// The strip's colours. Dark keeps the iOS terminal palette's fixed values; light
/// is a subtle system fill with label colours, so the strip follows the window's
/// appearance rather than the user's Ghostty theme.
private struct LeoStripPalette {
    let colorScheme: ColorScheme

    var background: Color {
        colorScheme == .dark ? Color(red: 0.07, green: 0.07, blue: 0.09) : Color(nsColor: .labelColor).opacity(0.07)
    }

    var foreground: Color {
        colorScheme == .dark ? Color(red: 0.88, green: 0.89, blue: 0.91) : Color(nsColor: .labelColor)
    }

    var secondary: Color {
        colorScheme == .dark ? Color(white: 0.6) : Color(nsColor: .secondaryLabelColor)
    }
}

/// A read-only preview of what the agent's terminal is doing: the last few
/// content rows in a small monospaced font. Every row has a fixed height, so
/// the strip never changes size as output arrives (the thread's scroller has
/// hung on layout that depended on content before).
struct LeoChatTerminalStrip: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var feed: LeoTerminalStripFeed
    let agent: LeoAgentID
    let showTerminal: () -> Void
    let hide: () -> Void

    static let rowCount = TerminalStripLines.count
    private static let font = Font.system(size: 11, design: .monospaced)
    static let rowHeight: CGFloat = 14
    static let titleHeight: CGFloat = 20
    private static let verticalPadding: CGFloat = 6
    private static let cornerRadius: CGFloat = 12
    /// The gap between the strip and the pane's edges, and under it.
    static let margin: CGFloat = 8
    static let height = titleHeight + CGFloat(rowCount) * rowHeight + 2 * verticalPadding
    static let inset = height + 2 * margin

    private var palette: LeoStripPalette { LeoStripPalette(colorScheme: colorScheme) }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: showTerminal) {
                VStack(alignment: .leading, spacing: 0) {
                    title
                    ForEach(0 ..< Self.rowCount, id: \.self) { index in
                        Text(row(index))
                            .font(Self.font)
                            .foregroundStyle(palette.foreground)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(height: Self.rowHeight, alignment: .leading)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, Self.verticalPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show Terminal")
            Button(action: hide) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 28, height: Self.titleHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, Self.verticalPadding)
            .padding(.trailing, 4)
            .help("Hide Live Terminal")
            .accessibilityLabel("Hide Live Terminal")
        }
        .frame(height: Self.height)
        // The later .background draws behind the earlier: the tint over an opaque base.
        // Opaque underneath: the strip overlays the scrolling thread, and a tint alone lets messages show through.
        .background(palette.background, in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .padding(.horizontal, Self.margin)
        .padding(.top, Self.margin)
    }

    private var title: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.green).frame(width: 8, height: 8)
            Text("Live").font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.secondary)
            Spacer(minLength: 0)
        }
        .frame(height: Self.titleHeight)
    }

    private func row(_ index: Int) -> String {
        let lines = feed.lines(for: agent)
        return index < lines.count ? lines[index] : ""
    }
}

/// What stands where a hidden strip was: a small "Live" button that brings it back.
struct LeoChatLivePill: View {
    let reveal: () -> Void

    private static let height: CGFloat = 20
    private static let margin: CGFloat = 6
    static let inset = height + 2 * margin

    var body: some View {
        Button(action: reveal) {
            HStack(spacing: 4) {
                Circle().fill(Color.green).frame(width: 6, height: 6)
                Text("Live").font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 8)
            .frame(height: Self.height)
            .background(.quaternary, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Show Live Terminal")
        .accessibilityLabel("Show Live Terminal")
        .padding(.top, Self.margin)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// Draws a `LeoChatStrip` at the top of the chat pane.
struct LeoChatStripOverlay: View {
    let strip: LeoChatStrip

    var body: some View {
        switch strip.kind {
        case .strip: LeoChatTerminalStrip(feed: strip.feed, agent: strip.agent, showTerminal: strip.showTerminal, hide: strip.hide)
        case .pill: LeoChatLivePill(reveal: strip.reveal)
        }
    }
}
