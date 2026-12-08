import AppKit
import LeoKit

/// The outline popover: the file's symbols by kind, each with its line. Its rows are Go to
/// Symbol's (`LeoSymbolRowView`), in one line. Choosing a row asks `onSelect` to go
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
        table.rowHeight = LeoSymbolRowView.oneLineHeight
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
        let view = LeoSymbolRowView(layout: .oneLine)
        view.show(LeoSymbolFilter.Item(entry: entry, title: entry.name, nameIndices: []))
        return view
    }

    @objc private func choose(_ sender: Any?) {
        guard table.clickedRow >= 0, case .entry(let entry) = rows[table.clickedRow] else { return }
        onSelect(entry.line)
    }
}
