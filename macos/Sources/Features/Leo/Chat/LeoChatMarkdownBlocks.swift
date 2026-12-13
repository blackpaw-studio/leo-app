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
/// Lays table cells out in columns, row-major. A column is as wide as its
/// widest cell, up to `maxColumnWidth`; longer text wraps inside it and its
/// row grows to fit. Everything is measured here, in one pass, so the size
/// never depends on view state: a lazily recycled row lays out identically
/// the first time and every time.
private struct LeoChatTableLayout: Layout {
    let columns: Int
    let maxColumnWidth: CGFloat

    private func rows(_ subviews: Subviews) -> [[LayoutSubview]] {
        guard columns > 0 else { return [] }
        return stride(from: 0, to: subviews.count, by: columns).map { Array(subviews[$0..<min($0 + columns, subviews.count)]) }
    }

    private func metrics(_ subviews: Subviews) -> (widths: [CGFloat], heights: [CGFloat]) {
        let rows = rows(subviews)
        let widths = (0..<columns).map { column in
            let natural = rows.compactMap { $0[safe: column]?.sizeThatFits(.unspecified).width }.max() ?? 0
            return min(natural, maxColumnWidth)
        }
        let heights = rows.map { row in
            row.enumerated().map { column, cell in
                cell.sizeThatFits(ProposedViewSize(width: widths[column], height: nil)).height
            }.max() ?? 0
        }
        return (widths, heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let measured = metrics(subviews)
        return CGSize(width: measured.widths.reduce(0, +), height: measured.heights.reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let measured = metrics(subviews)
        var y = bounds.minY
        for (rowIndex, row) in rows(subviews).enumerated() {
            var x = bounds.minX
            for (column, cell) in row.enumerated() {
                cell.place(
                    at: CGPoint(x: x, y: y), anchor: .topLeading,
                    proposal: ProposedViewSize(width: measured.widths[column], height: measured.heights[rowIndex]))
                x += measured.widths[column]
            }
            y += measured.heights[rowIndex]
        }
    }
}

/// A grid with hairlines. A table wider than the bubble scrolls sideways.
struct LeoChatMarkdownTable: View {
    let table: LeoMarkdownTable
    let isMine: Bool

    /// The widest a column's text gets before it wraps, plus the cell padding either side.
    static let maxCellWidth: CGFloat = 320
    private static let horizontalPadding: CGFloat = 8

    var body: some View {
        ScrollView(.horizontal) {
            LeoChatTableLayout(columns: table.header.count, maxColumnWidth: Self.maxCellWidth + 2 * Self.horizontalPadding) {
                cells(table.header, isHeader: true)
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                    cells(row, isHeader: false)
                }
            }
            .overlay(Rectangle().stroke(LeoChatMarkdownStyle.hairline(isMine: isMine), lineWidth: 1))
        }
        .scrollIndicators(.automatic)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Exactly one cell per header column, so rows always line up.
    private func cells(_ row: [[LeoMarkdownRun]], isHeader: Bool) -> some View {
        ForEach(0..<table.header.count, id: \.self) { column in
            let alignment = Self.alignment(table.alignments[safe: column] ?? .leading)
            Text(LeoChatMarkdownStyle.attributed(row[safe: column] ?? [], isMine: isMine))
                .fontWeight(isHeader ? .semibold : nil)
                .multilineTextAlignment(alignment.text)
                .padding(.horizontal, Self.horizontalPadding)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment.frame)
                .background(isHeader ? LeoChatMarkdownStyle.blockFill(isMine: isMine) : Color.clear)
                .overlay(Rectangle().stroke(LeoChatMarkdownStyle.hairline(isMine: isMine), lineWidth: 0.5))
        }
    }

    private static func alignment(_ source: LeoMarkdownTable.Alignment) -> (frame: Alignment, text: TextAlignment) {
        switch source {
        case .leading: (.leading, .leading)
        case .center: (.center, .center)
        case .trailing: (.trailing, .trailing)
        }
    }
}
