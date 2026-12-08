import AppKit
import Combine
import LeoKit

/// The navigator's Search mode (spec 04, mockup 04): the fields, "9 results in 5 files" with
/// Collapse All, the results grouped by file, and the footer with Replace All and the search's
/// stats. It binds to the row's `LeoProjectSearchModel`; clicking a match opens it through
/// `LeoSearchResultOpener`, which previews the replacements in the editor.
///
/// The model publishes once per result file (up to 2,000), so the list is redrawn at most once
/// per `redrawInterval`, not per change.
final class LeoSearchNavigatorViewController: NSViewController {
    static let redrawInterval: TimeInterval = 0.05

    let search: LeoProjectSearchModel
    let opener: LeoSearchResultOpener?
    /// Replace All's planning, writing and undo; nil leaves the button off.
    let replace: LeoReplaceAllCoordinator?
    /// Replace All: plans and asks (wired to `replace`); the button stays off until it is set.
    var onReplaceAll: (() -> Void)? {
        didSet { if isViewLoaded { reloadNow() } }
    }
    /// The navigator took the keyboard (⌘G then steps its results).
    var onFocus: () -> Void = {}

    let fields = LeoSearchFieldsView()
    let tableView = LeoSearchResultsTableView()
    private let summaryLabel = NSTextField(labelWithString: "")
    private let collapseButton = NSButton(title: "Collapse All", target: nil, action: nil)
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let replaceButton = NSButton(title: "Replace All", target: nil, action: nil)
    private let replaceNoteLabel = NSTextField(wrappingLabelWithString: "")
    private let statsLabel = NSTextField(labelWithString: "")
    let noticeView = NSStackView()
    let noticeLabel = NSTextField(wrappingLabelWithString: "")
    let undoButton = NSButton(title: "Undo Replace All", target: nil, action: nil)
    let dismissButton = NSButton(title: "Dismiss", target: nil, action: nil)
    /// The confirmation sheet while it is up.
    var confirmationAlert: NSAlert?
    private let progress = NSProgressIndicator()

    private(set) var rows: [LeoSearchNavigatorRow] = []
    private var filesByPath: [String: LeoSearchFileResult] = [:]
    private var subscription: AnyCancellable?
    private var replaceSubscription: AnyCancellable?
    private var isRedrawScheduled = false

    init(search: LeoProjectSearchModel, opener: LeoSearchResultOpener?, replace: LeoReplaceAllCoordinator? = nil) {
        self.search = search
        self.opener = opener
        self.replace = replace
        super.init(nibName: nil, bundle: nil)
        fields.search = search
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = LeoSearchNavigatorView()
        root.navigator = self
        view = root
        build(in: root)
        subscription = search.objectWillChange.sink { [weak self] in self?.scheduleRedraw() }
        replaceSubscription = replace?.objectWillChange.sink { [weak self] in self?.scheduleRedraw() }
        reloadNow()
    }

    // MARK: What it shows

    var summaryText: String? { summaryLabel.isHidden ? nil : summaryLabel.stringValue }
    var collapseTitle: String { collapseButton.title }
    var footerText: String? { statsLabel.isHidden ? nil : statsLabel.stringValue }
    var replaceAllTitle: String { replaceButton.title }
    var isReplaceAllEnabled: Bool { !replaceButton.isHidden && replaceButton.isEnabled }
    var replaceNote: String? { replaceNoteLabel.isHidden ? nil : replaceNoteLabel.stringValue }
    var message: String? { messageLabel.isHidden ? nil : messageLabel.stringValue }

    func fileHeader(for path: String) -> LeoSearchFileHeader? {
        filesByPath[path].map { LeoSearchFileHeader($0, isDeleted: search.isDeleted(path)) }
    }

    func match(at row: LeoSearchNavigatorRow) -> LeoSearchMatch? {
        guard case .match(let path, let index) = row, let file = filesByPath[path], file.matches.indices.contains(index) else { return nil }
        return file.matches[index]
    }

    // MARK: Redrawing

    private func scheduleRedraw() {
        guard !isRedrawScheduled else { return }
        isRedrawScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.redrawInterval) { [weak self] in
            guard let self, isRedrawScheduled else { return }
            reloadNow()
        }
    }

    /// Shows the model as it is now (tests, and the coalesced redraw).
    func reloadNow() {
        isRedrawScheduled = false
        guard isViewLoaded else { return }
        fields.show(search.input)
        fields.show(problem: search.problem)
        let results = search.resultsText
        summaryLabel.stringValue = results ?? ""
        summaryLabel.isHidden = results == nil
        collapseButton.title = search.areAllCollapsed ? "Expand All" : "Collapse All"
        collapseButton.isHidden = search.files.isEmpty
        if search.phase == .searching || search.phase == .pending {
            progress.startAnimation(nil)
        } else {
            progress.stopAnimation(nil)
        }
        let messages = [listProblem, search.truncationMessage].compactMap { $0 }
        messageLabel.stringValue = messages.joined(separator: "\n")
        messageLabel.isHidden = messages.isEmpty
        reloadRows()
        reloadFooter()
    }

    /// A problem that isn't about one field: shown above the list.
    private var listProblem: String? {
        switch search.problem {
        case .none, .invalidPattern, .invalidGlob: nil
        case .some(let problem): problem.message
        }
    }

    private func reloadRows() {
        let selected = rows.indices.contains(tableView.selectedRow) ? rows[tableView.selectedRow] : nil
        filesByPath = Dictionary(search.files.map { ($0.path, $0) }) { first, _ in first }
        let collapsed = search.collapsed
        rows = search.files.flatMap { file -> [LeoSearchNavigatorRow] in
            let header = LeoSearchNavigatorRow.file(path: file.path)
            guard !collapsed.contains(file.path) else { return [header] }
            return [header] + file.matches.indices.map { .match(path: file.path, index: $0) }
        }
        tableView.reloadData()
        if let selected, let index = rows.firstIndex(of: selected) {
            tableView.selectRowIndexes([index], byExtendingSelection: false)
        }
    }

    private func reloadFooter() {
        let label = search.replaceLabel
        replaceButton.title = label ?? "Replace All"
        replaceButton.isHidden = label == nil
        replaceButton.isEnabled = search.canReplaceAll && onReplaceAll != nil && replace?.isBusy != true && replace?.confirmation == nil
        let reason = label == nil ? nil : search.replaceDisabledReason
        replaceNoteLabel.stringValue = reason ?? ""
        replaceNoteLabel.isHidden = reason == nil
        replaceButton.toolTip = reason
        let stats = search.footerText
        statsLabel.stringValue = stats ?? ""
        statsLabel.toolTip = stats
        statsLabel.isHidden = stats == nil
        reloadNotice()
        syncConfirmationSheet()
    }

    // MARK: Actions

    func toggleCollapseAll() {
        if search.areAllCollapsed { search.expandAll() } else { search.collapseAll() }
    }

    @objc private func collapseClicked(_ sender: Any?) { toggleCollapseAll() }

    @objc private func replaceClicked(_ sender: Any?) { requestReplaceAll() }

    @objc private func rowClicked(_ sender: Any?) {
        activate(row: tableView.clickedRow)
    }

    /// A file row folds or unfolds; a match row opens.
    func activate(row index: Int) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        switch row {
        case .file(let path): search.toggleCollapsed(path)
        case .match(let path, _):
            guard let match = match(at: row) else { return }
            Task { await opener?.open(path: path, match: match) }
        }
    }

    /// ⌘G/⇧⌘G: selects and opens the next (or previous) match, wrapping, unfolding its file.
    @discardableResult
    func stepResult(forward: Bool) -> Bool {
        let all = search.files.flatMap { file in file.matches.indices.map { LeoSearchNavigatorRow.match(path: file.path, index: $0) } }
        guard !all.isEmpty else { return false }
        let current = rows.indices.contains(tableView.selectedRow) ? all.firstIndex(of: rows[tableView.selectedRow]) : nil
        let next = current.map { ($0 + (forward ? 1 : all.count - 1)) % all.count } ?? (forward ? 0 : all.count - 1)
        select(all[next])
        activate(row: tableView.selectedRow)
        return true
    }

    /// The `number`th match (1-based, across files), selected and opened (the capture fixture).
    func openMatch(number: Int) async -> Bool {
        let all = search.files.flatMap { file in file.matches.indices.map { LeoSearchNavigatorRow.match(path: file.path, index: $0) } }
        guard all.indices.contains(number - 1) else { return false }
        let row = all[number - 1]
        select(row)
        guard let match = match(at: row) else { return false }
        await opener?.open(path: row.path, match: match)
        return true
    }

    /// Selects `row`, unfolding its file first, and scrolls it into view.
    private func select(_ row: LeoSearchNavigatorRow) {
        if search.collapsed.contains(row.path) { search.toggleCollapsed(row.path) }
        reloadNow()
        guard let index = rows.firstIndex(of: row) else { return }
        tableView.selectRowIndexes([index], byExtendingSelection: false)
        tableView.scrollRowToVisible(index)
    }

    var hasFocus: Bool {
        guard let responder = view.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: view)
    }

    func focusQuery() {
        guard let field = fields.textField(.query) else { return }
        view.window?.makeFirstResponder(field)
    }

    // MARK: Building

    private func build(in root: NSView) {
        collapseButton.target = self
        collapseButton.action = #selector(collapseClicked(_:))
        collapseButton.isBordered = false
        collapseButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        collapseButton.contentTintColor = .secondaryLabelColor
        summaryLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        summaryLabel.textColor = .secondaryLabelColor
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        let summary = NSStackView(views: [summaryLabel, progress, NSView(), collapseButton])
        summary.orientation = .horizontal
        summary.spacing = 6
        messageLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.isHidden = true
        let scrollView = configureTable()
        let footer = makeFooter()
        let top = NSStackView(views: [fields, summary, messageLabel])
        top.orientation = .vertical
        top.alignment = .width
        top.spacing = 8
        top.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 4, right: 10)
        let stack = NSStackView(views: [top, scrollView, footer])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        scrollView.setContentHuggingPriority(.init(1), for: .vertical)
        root.setAccessibilityLabel("Search")
    }

    private func configureTable() -> NSScrollView {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("result"))
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.rowSizeStyle = .custom
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.backgroundColor = .clear
        tableView.usesAutomaticRowHeights = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked(_:))
        tableView.onReturn = { [weak self] in
            guard let self else { return }
            activate(row: tableView.selectedRow)
        }
        tableView.setAccessibilityLabel("Search results")
        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        return scrollView
    }

    private func makeFooter() -> NSView {
        replaceButton.target = self
        replaceButton.action = #selector(replaceClicked(_:))
        replaceButton.bezelStyle = .push
        replaceButton.controlSize = .large
        replaceButton.bezelColor = .controlAccentColor
        replaceButton.image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)
        replaceButton.imagePosition = .imageLeading
        replaceNoteLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        replaceNoteLabel.textColor = .secondaryLabelColor
        replaceNoteLabel.alignment = .center
        statsLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statsLabel.textColor = .tertiaryLabelColor
        statsLabel.alignment = .center
        statsLabel.lineBreakMode = .byTruncatingTail
        statsLabel.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let footer = NSStackView(views: [replaceButton, replaceNoteLabel, buildNotice(), statsLabel])
        footer.orientation = .vertical
        footer.alignment = .width
        footer.spacing = 6
        footer.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 10, right: 10)
        return footer
    }
}

extension LeoSearchNavigatorViewController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard rows.indices.contains(row), case .file = rows[row] else { return 20 }
        return 24
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        guard rows.indices.contains(index) else { return nil }
        let row = rows[index]
        switch row {
        case .file(let path):
            let view = tableView.makeView(withIdentifier: LeoSearchFileRowView.identifier, owner: self) as? LeoSearchFileRowView
                ?? LeoSearchFileRowView()
            if let header = fileHeader(for: path) { view.show(header, isCollapsed: search.collapsed.contains(path)) }
            return view
        case .match:
            let view = tableView.makeView(withIdentifier: LeoSearchMatchRowView.identifier, owner: self) as? LeoSearchMatchRowView
                ?? LeoSearchMatchRowView()
            if let match = match(at: row) {
                view.show(match, replacements: LeoSearchResultText.replacements(for: match, input: search.input))
            }
            return view
        }
    }
}

/// The navigator's root view: ⌘G/⇧⌘G step its results while it holds the keyboard.
final class LeoSearchNavigatorView: NSView {
    weak var navigator: LeoSearchNavigatorViewController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let navigator, navigator.hasFocus, let action = LeoFindableTextView.finderAction(for: event),
              action == .nextMatch || action == .previousMatch,
              LeoSearchResultStepping.steps(focus: .searchNavigator, searchIsLastNavigator: true, hasResults: !navigator.search.files.isEmpty)
        else { return super.performKeyEquivalent(with: event) }
        return navigator.stepResult(forward: action == .nextMatch)
    }
}

/// The results list: Return opens the selected row.
final class LeoSearchResultsTableView: NSTableView {
    var onReturn: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { return onReturn() }
        super.keyDown(with: event)
    }
}
