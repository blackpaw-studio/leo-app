import AppKit
import Combine
import LeoKit

/// The navigator column in Changes mode: the scope card (its menu is the Compare menu), a summary,
/// one row per changed file, and the footer that offers to commit what is uncommitted.
final class LeoChangesNavigatorViewController: NSViewController {
    let model: LeoChangesModel
    private weak var rowPane: LeoRowPane?
    private let scopeCard = LeoScopeCardView()
    #if DEBUG
    /// The card a fixture menu pops up under.
    var fixtureMenuAnchor: NSView? { scopeCard }
    #endif
    private let countsLabel = NSTextField(labelWithString: "")
    private let viewedLabel = NSTextField(labelWithString: "")
    private let table = NSTableView()
    private let scrollView = NSScrollView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private let footerDot = NSView()
    private let footerLabel = NSTextField(labelWithString: "")
    private let commitButton = NSButton(title: "Commit\u{2026}", target: nil, action: nil)
    private let footer = NSStackView()
    private var rows: [LeoChangesRowModel] = []
    private var isSyncing = false
    private var subscriptions: Set<AnyCancellable> = []
    private let ageFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    init(model: LeoChangesModel, rowPane: LeoRowPane? = nil) {
        self.model = model
        self.rowPane = rowPane
        super.init(nibName: nil, bundle: nil)
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &subscriptions)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Readable state (tests and accessibility)

    var scopeTitle: String { LeoScopeCardModel(scope: model.scope, set: model.changeSet).title }
    var scopeSubtitle: String { LeoScopeCardModel(scope: model.scope, set: model.changeSet).subtitle }
    var summaryText: String { LeoChangesSummary(model: model).text }
    var rowTitles: [String] { LeoChangesRowModel.rows(for: model).map(\.name) }
    var footerText: String? { footerContent }
    var emptyMessage: String? { emptyContent }

    private var footerContent: String? {
        guard model.scope == .allChanges, model.changeSet?.fallback == nil else { return nil }
        return LeoChangesFooter.text(uncommittedCount: model.uncommittedFileCount)
    }

    private var emptyContent: String? {
        switch model.phase {
        case .notRepository: return "This folder isn\u{2019}t a git repository."
        case .failed(let message): return message
        case .idle, .loading: return model.files.isEmpty ? "Loading\u{2026}" : nil
        case .ready: return model.files.isEmpty ? "No changes." : nil
        }
    }

    // MARK: Actions

    func focusList() {
        view.window?.makeFirstResponder(table)
    }

    func selectRow(_ row: Int) {
        let rows = LeoChangesRowModel.rows(for: model)
        guard rows.indices.contains(row) else { return }
        model.selectedPath = rows[row].path
        rowPane?.showChanges()
    }

    func toggleViewed(row: Int) {
        let rows = LeoChangesRowModel.rows(for: model)
        guard rows.indices.contains(row) else { return }
        model.toggleViewed(rows[row].path)
    }

    /// "Commit…": the Uncommitted scope, where the commit form lives.
    func commitClicked() async {
        await model.setScope(.uncommitted)
    }

    @objc private func commitButtonClicked(_ sender: Any?) {
        Task { await commitClicked() }
    }

    @objc private func rowClicked(_ sender: Any?) {
        let row = table.clickedRow
        guard row >= 0 else { return }
        selectRow(row)
    }

    // MARK: View

    override func loadView() {
        scopeCard.onClick = { [weak self] card in self?.showScopeMenu(from: card) }
        for label in [countsLabel, viewedLabel] {
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
        }
        countsLabel.lineBreakMode = .byTruncatingTail
        countsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let summary = NSStackView(views: [countsLabel, NSView(), viewedLabel])
        summary.orientation = .horizontal
        summary.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("change"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .sourceList
        table.rowHeight = LeoChangesRowCell.height
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked(_:))
        table.setAccessibilityLabel("Changed files")
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        emptyLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center

        let separator = NSBox()
        separator.boxType = .separator
        footerDot.wantsLayer = true
        footerDot.layer?.backgroundColor = NSColor.systemOrange.cgColor
        footerDot.layer?.cornerRadius = 3.5
        footerDot.translatesAutoresizingMaskIntoConstraints = false
        footerDot.widthAnchor.constraint(equalToConstant: 7).isActive = true
        footerDot.heightAnchor.constraint(equalToConstant: 7).isActive = true
        footerLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        footerLabel.textColor = .secondaryLabelColor
        footerLabel.lineBreakMode = .byTruncatingTail
        footerLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        commitButton.isBordered = false
        commitButton.contentTintColor = .controlAccentColor
        commitButton.target = self
        commitButton.action = #selector(commitButtonClicked(_:))
        footer.setViews([footerDot, footerLabel, NSView(), commitButton], in: .leading)
        footer.orientation = .horizontal
        footer.spacing = 6
        footer.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 10)

        let content = NSStackView(views: [scopeCard, summary, scrollView, emptyLabel, separator, footer])
        content.orientation = .vertical
        content.spacing = 0
        content.alignment = .width
        content.setCustomSpacing(8, after: scopeCard)
        content.edgeInsets = NSEdgeInsets(top: 4, left: 0, bottom: 0, right: 0)
        content.setAccessibilityLabel("Changes")
        view = content
        sync()
    }

    /// Makes the views match the model: the card, summary, rows and footer.
    func sync() {
        guard isViewLoaded else { return }
        let card = LeoScopeCardModel(scope: model.scope, set: model.changeSet)
        scopeCard.show(title: card.title, subtitle: card.subtitle)
        let summary = LeoChangesSummary(model: model)
        let counts = NSMutableAttributedString(string: "\(summary.fileCount) \(summary.fileCount == 1 ? "file" : "files") ")
        counts.append(NSAttributedString(string: "+\(summary.additions)", attributes: [.foregroundColor: NSColor.systemGreen]))
        counts.append(NSAttributedString(string: " "))
        counts.append(NSAttributedString(string: "\u{2212}\(summary.deletions)", attributes: [.foregroundColor: NSColor.systemRed]))
        countsLabel.attributedStringValue = counts
        countsLabel.setAccessibilityLabel(summary.countsText)
        viewedLabel.stringValue = summary.viewedText

        let selected = model.selectedPath
        rows = LeoChangesRowModel.rows(for: model)
        isSyncing = true
        table.reloadData()
        if let selected, let index = rows.firstIndex(where: { $0.path == selected }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
        isSyncing = false

        let empty = emptyContent
        emptyLabel.stringValue = empty ?? ""
        emptyLabel.isHidden = empty == nil
        scrollView.isHidden = empty != nil
        let text = footerContent
        footerLabel.stringValue = text ?? ""
        footer.isHidden = text == nil
    }

    // MARK: Scope menu

    private func showScopeMenu(from card: NSView) {
        Task { @MainActor [weak self, weak card] in
            guard let self, let card else { return }
            let choices = await model.scopeChoices()
            let input = LeoScopeMenuModel.Input(
                scope: model.scope, set: model.changeSet, allChangesCount: model.allChangesCount, uncommittedCount: model.gitBadges.count,
                commits: choices.commits, branches: choices.branches, hideWhitespace: model.hideWhitespace,
                collapsesUnchanged: model.collapsesUnchanged)
            let menu = LeoScopeMenuBuilder(model: LeoScopeMenuModel(input), model: model, ageFormatter: ageFormatter).makeMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: card.bounds.height + 4), in: card)
        }
    }

    /// The Compare menu as it opens now, for tests and the capture fixture.
    func makeScopeMenu(commits: [LeoGitCommit], branches: [String]) -> NSMenu {
        let input = LeoScopeMenuModel.Input(
            scope: model.scope, set: model.changeSet, allChangesCount: model.allChangesCount, uncommittedCount: model.gitBadges.count,
            commits: commits, branches: branches, hideWhitespace: model.hideWhitespace, collapsesUnchanged: model.collapsesUnchanged)
        return LeoScopeMenuBuilder(model: LeoScopeMenuModel(input), model: model, ageFormatter: ageFormatter).makeMenu()
    }
}

// MARK: - Table

extension LeoChangesNavigatorViewController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("LeoChangesRowCell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? LeoChangesRowCell ?? LeoChangesRowCell(identifier: identifier)
        cell.show(rows[row])
        cell.onToggleViewed = { [weak self] path in self?.model.toggleViewed(path) }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncing, rows.indices.contains(table.selectedRow) else { return }
        selectRow(table.selectedRow)
    }
}
