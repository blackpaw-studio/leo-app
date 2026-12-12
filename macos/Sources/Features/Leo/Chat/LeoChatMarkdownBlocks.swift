import LeoKit
import SwiftUI

/// A message's text: today's single attributed Text when it has no block
/// syntax (same look, same cost), otherwise one SwiftUI view per Markdown
/// block. Parsed once per text (`LeoChatTextCache`), styled per bubble side.
/// Selection works within one block at a time.
struct LeoChatMarkdownBody: View {
    let text: String
    var isMine = false

    var body: some View {
        switch Self.content(text, isMine: isMine) {
        case .inline(let attributed):
            Text(attributed)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .blocks(let document):
            LeoChatMarkdownBlockStack(blocks: document.blocks, isMine: isMine, depth: 0)
        }
    }

    /// App-wide, like `LeoChatThumbnailLoader.shared`: one per bubble side,
    /// since your own bubbles restyle links and code.
    private static let cacheCountLimit = 500
    private static let cacheCostLimit = 4_000_000  // UTF-16 units across all entries
    private static let theirs = LeoChatTextCache<LeoChatMarkdownContent>(countLimit: cacheCountLimit, totalCostLimit: cacheCostLimit) {
        build($0, isMine: false)
    }
    private static let mine = LeoChatTextCache<LeoChatMarkdownContent>(countLimit: cacheCountLimit, totalCostLimit: cacheCostLimit) {
        build($0, isMine: true)
    }

    static func content(_ text: String, isMine: Bool) -> LeoChatMarkdownContent {
        (isMine ? mine : theirs).value(text)
    }

    private static func build(_ text: String, isMine: Bool) -> LeoChatMarkdownContent {
        switch LeoChatMarkdown.content(text) {
        case .inline(let attributed): .inline(LeoChatMarkdownStyle.styleInline(attributed, isMine: isMine))
        case .blocks(let document): .blocks(document)
        }
    }
}

struct LeoChatMarkdownBlockStack: View {
    let blocks: [LeoMarkdownBlock]
    let isMine: Bool
    let depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                LeoChatMarkdownBlockView(block: block, isMine: isMine, depth: depth)
            }
        }
    }
}

struct LeoChatMarkdownBlockView: View {
    let block: LeoMarkdownBlock
    let isMine: Bool
    let depth: Int
    @Environment(\.leoChatCopy) private var copy

    var body: some View {
        switch block {
        case .paragraph(let runs):
            textBlock(runs)
        case .heading(let level, let runs):
            textBlock(runs).font(LeoChatMarkdownStyle.headingStyle(level: level).font)
        case .list(let list):
            LeoChatMarkdownList(list: list, isMine: isMine, depth: depth)
        case .code(_, let text):
            LeoChatCodeBlock(code: text, isMine: isMine, copy: copy)
        case .quote(let inner):
            LeoChatMarkdownBlockStack(blocks: inner, isMine: isMine, depth: depth + 1)
                .foregroundStyle(isMine ? AnyShapeStyle(Color.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(LeoChatMarkdownStyle.quoteBar(isMine: isMine)).frame(width: 3)
                }
        case .rule:
            Rectangle().fill(LeoChatMarkdownStyle.hairline(isMine: isMine)).frame(height: 1)
        case .table(let table):
            LeoChatMarkdownTable(table: table, isMine: isMine)
        }
    }

    private func textBlock(_ runs: [LeoMarkdownRun]) -> some View {
        Text(LeoChatMarkdownStyle.attributed(runs, isMine: isMine))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct LeoChatMarkdownList: View {
    let list: LeoMarkdownList
    let isMine: Bool
    let depth: Int

    private static let bullets = ["•", "◦", "▪"]
    private static let markerWidth: CGFloat = 18
    private static let taskIndent: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(list.items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    // A task item's checkbox glyph is its marker; no bullet beside it.
                    if !LeoChatMarkdown.isTaskItem(item) {
                        Text(marker(at: index))
                            .monospacedDigit()
                            .frame(minWidth: Self.markerWidth, alignment: .trailing)
                    }
                    LeoChatMarkdownBlockStack(blocks: item, isMine: isMine, depth: depth + 1)
                }
                .padding(.leading, LeoChatMarkdown.isTaskItem(item) ? Self.taskIndent : 0)
            }
        }
    }

    private func marker(at index: Int) -> String {
        list.isOrdered ? "\(list.start + index)." : Self.bullets[depth % Self.bullets.count]
    }
}

/// Where "Copy" puts a code block's text; the system pasteboard unless a test injects one.
private struct LeoChatCopyKey: EnvironmentKey {
    static let defaultValue: @MainActor (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

extension EnvironmentValues {
    var leoChatCopy: @MainActor (String) -> Void {
        get { self[LeoChatCopyKey.self] }
        set { self[LeoChatCopyKey.self] = newValue }
    }
}

/// Monospaced and unwrapped: long lines scroll sideways inside the bubble.
/// A Copy button appears at the top-trailing corner on hover (it stays in the
/// accessibility tree and focus order while hidden).
struct LeoChatCodeBlock: View {
    let code: String
    let isMine: Bool
    let copy: @MainActor (String) -> Void
    @State private var isHovering = false
    @State private var didCopy = false

    func copyCode() {
        copy(code)
        didCopy = true
    }

    var body: some View {
        ScrollView(.horizontal) {
            Text(code)
                .font(.system(size: LeoChatMarkdownStyle.codeSize, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize()
                .padding(8)
        }
        .scrollIndicators(.automatic)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(LeoChatMarkdownStyle.blockFill(isMine: isMine)))
        .overlay(alignment: .topTrailing) { copyButton }
        .onHover { isHovering = $0; if !$0 { didCopy = false } }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var copyButton: some View {
        Button(action: copyCode) {
            Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: .medium))
                .frame(width: 22, height: 22)
                .background(Circle().fill(LeoChatMarkdownStyle.blockFill(isMine: isMine)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(4)
        .opacity(isHovering ? 1 : 0)
        .help("Copy code")
        .accessibilityLabel("Copy code")
        .accessibilityIdentifier("chat.code.copy")
    }
}

/// Each column's unwrapped text width, measured from a hidden copy of its cells.
private struct LeoChatColumnWidthsKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { max($0, $1) }
    }
}

/// A grid with hairlines. A column is as wide as its longest cell up to a cap;
/// longer text wraps inside it. A table wider than the bubble scrolls sideways.
struct LeoChatMarkdownTable: View {
    let table: LeoMarkdownTable
    let isMine: Bool
    @State private var naturalWidths: [Int: CGFloat] = [:]

    static let maxCellWidth: CGFloat = 320

    var body: some View {
        ScrollView(.horizontal) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { cells(table.header, isHeader: true) }
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                    GridRow { cells(row, isHeader: false) }
                }
            }
            .overlay(Rectangle().stroke(LeoChatMarkdownStyle.hairline(isMine: isMine), lineWidth: 1))
            .onPreferenceChange(LeoChatColumnWidthsKey.self) { naturalWidths = $0 }
        }
        .scrollIndicators(.automatic)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func cells(_ row: [[LeoMarkdownRun]], isHeader: Bool) -> some View {
        ForEach(Array(row.enumerated()), id: \.offset) { column, runs in
            let alignment = Self.alignment(table.alignments[safe: column] ?? .leading)
            let text = Text(LeoChatMarkdownStyle.attributed(runs, isMine: isMine))
                .fontWeight(isHeader ? .semibold : nil)
            text
                .textSelection(.enabled)
                .multilineTextAlignment(alignment.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: naturalWidths[column].map { min($0, Self.maxCellWidth) }, alignment: alignment.frame)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(isHeader ? LeoChatMarkdownStyle.blockFill(isMine: isMine) : Color.clear)
                .overlay(Rectangle().stroke(LeoChatMarkdownStyle.hairline(isMine: isMine), lineWidth: 0.5))
                .background(alignment: .topLeading) { measure(text, column: column) }
        }
    }

    /// A hidden, unwrapped copy: it adds nothing to the layout and reports its width.
    private func measure(_ text: some View, column: Int) -> some View {
        text.fixedSize()
            .hidden()
            .background(GeometryReader { proxy in
                Color.clear.preference(key: LeoChatColumnWidthsKey.self, value: [column: proxy.size.width])
            })
    }

    private static func alignment(_ source: LeoMarkdownTable.Alignment) -> (frame: Alignment, text: TextAlignment) {
        switch source {
        case .leading: (.leading, .leading)
        case .center: (.center, .center)
        case .trailing: (.trailing, .trailing)
        }
    }
}
