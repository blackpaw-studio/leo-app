import AppKit
import LeoKit

/// The popover over the diff header's path: every changed file in the navigator's order, one search
/// field above them. Typing filters (every word must be in the path), ↑ ↓ move, Return picks, Esc
/// closes, a click picks. Picking only sets the model's selection: the diff and the navigator follow.
final class LeoChangedFilePickerViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    static let size = NSSize(width: 480, height: 420)
    private static let footerHeight: CGFloat = 28

    /// Asked to dismiss the popover: after a pick, or on Esc.
    var onClose: () -> Void = {}
    let searchField = NSSearchField()
    let table = NSTableView()
    private let scroll = NSScrollView()
    private let emptyLabel = NSTextField(labelWithString: "No matching files")
    private let footerButton = NSButton()
    private var scrollBottomToFooter: NSLayoutConstraint?
    private var scrollBottomToRoot: NSLayoutConstraint?
    private let model: LeoChangesModel
    private var allRows: [LeoChangesRowModel] = []
    private var rows: [LeoChangesRowModel] = []
    private var query = ""

    init(model: LeoChangesModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: State, for the tests and the host

    /// The files listed now, in order.
    var shownPaths: [String] { rows.map(\.path) }
    var highlightedPath: String? { rows.indices.contains(table.selectedRow) ? rows[table.selectedRow].path : nil }
    var isShowingNoMatches: Bool { !emptyLabel.isHidden }
    /// "and 37 more · Show All" while the list is capped; nil otherwise.
    var footerText: String? { footerButton.isHidden ? nil : footerButton.title }

    func isRowVisible(path: String) -> Bool {
        guard let index = rows.firstIndex(where: { $0.path == path }) else { return false }
        view.layoutSubtreeIfNeeded()
        return table.visibleRect.intersects(table.rect(ofRow: index))
    }

    // MARK: View

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        searchField.placeholderString = "Filter changed files"
        searchField.delegate = self
        searchField.setAccessibilityLabel("Filter changed files")
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = LeoChangesRowCell.height
        table.style = .plain
        table.intercellSpacing = .zero
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked(_:))
        table.setAccessibilityLabel("Changed files")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.isHidden = true
        footerButton.isBordered = false
        footerButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        footerButton.contentTintColor = .controlAccentColor
        footerButton.target = self
        footerButton.action = #selector(showAllClicked(_:))
        for subview in [searchField, scroll, footerButton, emptyLabel] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(subview)
        }
        let toFooter = scroll.bottomAnchor.constraint(equalTo: footerButton.topAnchor)
        let toRoot = scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        scrollBottomToFooter = toFooter
        scrollBottomToRoot = toRoot
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            scroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerButton.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerButton.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerButton.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            footerButton.heightAnchor.constraint(equalToConstant: Self.footerHeight),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            toRoot,
        ])
        view = root
        preferredContentSize = Self.size
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        refreshRows()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(searchField)
    }

    // MARK: Rows

    /// Rebuilds the rows from the model, keeping the query and the highlighted file.
    private func refreshRows() {
        allRows = LeoChangesRowModel.rows(for: model)
        applyQuery(keeping: highlightedPath)
        updateFooter()
    }

    /// Filters by `text`. The search field shows it, so the field and the rows never disagree.
    func setQuery(_ text: String) {
        if searchField.stringValue != text { searchField.stringValue = text }
        guard text != query else { return }
        query = text
        applyQuery(keeping: nil)
    }

    private func applyQuery(keeping path: String?) {
        let matching = Set(LeoChangedFileNavigation.filter(model.visibleFiles, query: query).map(\.path))
        rows = query.trimmingCharacters(in: .whitespaces).isEmpty ? allRows : allRows.filter { matching.contains($0.path) }
        table.reloadData()
        emptyLabel.isHidden = !rows.isEmpty
        // The file being looked at when nothing is typed; else the best match (the first).
        let target = path ?? (query.trimmingCharacters(in: .whitespaces).isEmpty ? model.selectedPath : nil)
        let index = target.flatMap { target in rows.firstIndex { $0.path == target } } ?? (rows.isEmpty ? nil : 0)
        guard let index else { return table.deselectAll(nil) }
        highlight(index, centered: true)
    }

    /// Highlights row `index`. A row put in view from afar (the picker opening, the query cleared) is
    /// centred; arrow keys scroll only as far as the next row needs.
    private func highlight(_ index: Int, centered: Bool = false) {
        table.selectRowIndexes([index], byExtendingSelection: false)
        view.layoutSubtreeIfNeeded()
        guard centered else { return table.scrollRowToVisible(index) }
        let clip = scroll.contentView
        let row = table.rect(ofRow: index)
        let target = clip.constrainBoundsRect(NSRect(x: 0, y: row.midY - clip.bounds.height / 2, width: clip.bounds.width, height: clip.bounds.height))
        clip.scroll(to: target.origin)
        scroll.reflectScrolledClipView(clip)
    }

    private func updateFooter() {
        let hidden = model.fileLimit.hidden
        footerButton.isHidden = hidden == 0
        if hidden > 0 { footerButton.title = "and \(hidden) more \u{00B7} Show All" }
        scrollBottomToFooter?.isActive = hidden > 0
        scrollBottomToRoot?.isActive = hidden == 0
    }

    /// "and N more · Show All": lifts the file cap and lists the rest.
    func showAll() async {
        await model.showAllFiles()
        refreshRows()
    }

    // MARK: Choosing

    func choose(path: String) {
        model.select(path: path)
        onClose()
    }

    private func move(by delta: Int) {
        guard !rows.isEmpty else { return }
        highlight(min(max(table.selectedRow + delta, 0), rows.count - 1))
    }

    @objc private func rowClicked(_ sender: Any?) {
        // A click selects its row before it sends the action, so the selection is the clicked row when AppKit reports none.
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard rows.indices.contains(row) else { return }
        choose(path: rows[row].path)
    }

    @objc private func showAllClicked(_ sender: Any?) {
        Task { await showAll() }
    }

    private func toggleViewed(_ path: String) {
        model.toggleViewed(path)
        refreshRows()
    }

    // MARK: Search field

    func controlTextDidChange(_ notification: Notification) {
        setQuery(searchField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)): move(by: 1)
        case #selector(NSResponder.moveUp(_:)): move(by: -1)
        case #selector(NSResponder.insertNewline(_:)):
            if let path = highlightedPath { choose(path: path) }
        case #selector(NSResponder.cancelOperation(_:)): onClose()
        default: return false
        }
        return true
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("LeoChangedFilePickerCell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? LeoChangesRowCell ?? LeoChangesRowCell(identifier: identifier)
        cell.show(rows[row])
        cell.onToggleViewed = { [weak self] path in self?.toggleViewed(path) }
        return cell
    }
}
