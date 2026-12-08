import AppKit
import LeoKit

/// The outline popover: the file's symbols by kind, each with its line. The row view is the
/// one the navigation spec's symbol navigator will share. Choosing a row asks `onSelect` to go
/// to its line (0-based).
final class LeoSymbolOutlineViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    enum Row: Equatable {
        case header(String)
        case entry(LeoJumpBar.OutlineEntry)
    }

    static let size = NSSize(width: 300, height: 320)
    var onSelect: (Int) -> Void = { _ in }
    private(set) var rows: [Row]
    private let table = NSTableView()

    init(sections: [LeoJumpBar.OutlineSection]) {
        rows = sections.flatMap { [Row.header($0.title)] + $0.entries.map(Row.entry) }
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("symbol"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 22
        table.style = .plain
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(choose(_:))
        table.setAccessibilityLabel("Symbols")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.frame = NSRect(origin: .zero, size: Self.size)
        view = scroll
        preferredContentSize = Self.size
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .header = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        !self.tableView(tableView, isGroupRow: row)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .header(let title):
            let label = NSTextField(labelWithString: title.uppercased())
            label.font = .systemFont(ofSize: 10, weight: .semibold)
            label.textColor = .secondaryLabelColor
            return label
        case .entry(let entry):
            return Self.entryView(entry)
        }
    }

    private static func entryView(_ entry: LeoJumpBar.OutlineEntry) -> NSView {
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol(for: entry.kind), accessibilityDescription: entry.kind) ?? NSImage())
        icon.contentTintColor = .secondaryLabelColor
        let name = NSTextField(labelWithString: LeoSFTPServerText.sanitized(entry.name))
        name.font = .systemFont(ofSize: NSFont.systemFontSize)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let line = NSTextField(labelWithString: String(entry.line + 1))
        line.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        line.textColor = .tertiaryLabelColor
        let stack = NSStackView(views: [icon, name, NSView(), line])
        stack.spacing = 6
        stack.setAccessibilityLabel("\(entry.name), \(entry.kind), line \(entry.line + 1)")
        return stack
    }

    /// The kind's badge letter as an SF Symbol (`c.square`, `m.square`, ...), so the popover matches
    /// Go to Symbol's C/S/E/P/M/F badges.
    private static func symbol(for kind: String) -> String {
        let badge = LeoSymbolKind.from(captureKind: kind).badge
        return badge == "?" ? "number.square" : "\(badge.lowercased()).square"
    }

    @objc private func choose(_ sender: Any?) {
        guard table.clickedRow >= 0, case .entry(let entry) = rows[table.clickedRow] else { return }
        onSelect(entry.line)
    }
}
