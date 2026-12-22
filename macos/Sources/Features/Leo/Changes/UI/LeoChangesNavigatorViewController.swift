import AppKit
import Combine
import LeoKit

/// The navigator column in Changes mode: the scope card (its menu is the Compare menu), a summary,
/// one row per changed file, and the footer that offers to commit what is uncommitted. In
/// Uncommitted the rows get stage checkboxes under a Changes header with Stage All, the selected
/// row offers Open and Discard, and the commit form takes the footer's place.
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
    /// "and 37 more · narrow with Search": under the list past its limit.
    /// "and 37 more · Show All": one borderless button, so the whole line is the click target.
    private let moreLabel = NSButton(title: "", target: nil, action: nil)
    private let footerDot = LeoStatusDotView(color: .systemOrange, diameter: 7)
    private let footerLabel = NSTextField(labelWithString: "")
    private let commitButton = NSButton(title: "Commit\u{2026}", target: nil, action: nil)
    private let footer = NSStackView()
    private let stagingCheckbox = NSButton(checkboxWithTitle: "Changes", target: nil, action: nil)
    private let stageAllButton = NSButton(title: "Stage All", target: nil, action: nil)
    private let stagingHeader = NSStackView()
    private let stagingNoteLabel = NSTextField(labelWithString: "")
    private let commitFormView = LeoCommitFormView()
    private let confirmDiscard: @MainActor (LeoChangesGitController.DiscardPrompt, NSWindow?) async -> Bool
    private let presentCommitFailure: @MainActor (String, NSWindow?) -> Void
    private var rows: [LeoChangesRowModel] = []
    /// What the file list last showed: a sync that would show the same (a keystroke in the
    /// commit form) leaves the table alone.
    private var shownList: ShownList?
    /// How often the file list has been reloaded (tests: a keystroke in the commit form shouldn't).
    private(set) var tableReloads = 0
    private var isSyncing = false
    private var subscriptions: Set<AnyCancellable> = []
    private let ageFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    init(
        model: LeoChangesModel, rowPane: LeoRowPane? = nil,
        confirmDiscard: @escaping @MainActor (LeoChangesGitController.DiscardPrompt, NSWindow?) async -> Bool = LeoChangesGitSheets.confirmDiscard,
        presentCommitFailure: @escaping @MainActor (String, NSWindow?) -> Void = LeoChangesGitSheets.presentCommitFailure
    ) {
        self.model = model
        self.rowPane = rowPane
        self.confirmDiscard = confirmDiscard
        self.presentCommitFailure = presentCommitFailure
        super.init(nibName: nil, bundle: nil)
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &subscriptions)
        model.git.$commitFailure
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.showCommitFailure() }
            .store(in: &subscriptions)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Readable state (tests and accessibility)

    var scopeTitle: String { LeoScopeCardModel(scope: model.scope, set: model.changeSet).title }
    var scopeSubtitle: String { LeoScopeCardModel(scope: model.scope, set: model.changeSet).subtitle }
    /// The scope card's second line as it shows now: the cache's age while offline.
    var scopeCachedSubtitle: String { model.cachedSubtitle ?? scopeSubtitle }
    var summaryText: String { LeoChangesSummary(model: model).text }
    var rowTitles: [String] { LeoChangesRowModel.rows(for: model).map(\.name) }
    var footerText: String? { footerContent }
    var emptyMessage: String? { emptyContent }
    /// The line under a list that was cut at its limit; nil while hidden.
    /// The More line's button.
    func pressShowAll() { showAllPressed() }

    @objc private func showAllPressed() { Task { await model.showAllFiles() } }
    var moreText: String? { isViewLoaded && !moreLabel.isHidden ? moreLabel.title : nil }
    /// The summary line's words while diffs are still arriving ("Loading 6 files…"); nil otherwise.
    var loadingSummaryText: String? { model.loadProgress.map { "Loading \($0.total) \($0.total == 1 ? "file" : "files")\u{2026}" } }

    private var footerContent: String? {
        guard model.scope == .allChanges, model.changeSet?.fallback == nil else { return nil }
        return LeoChangesFooter.text(uncommittedCount: model.uncommittedFileCount)
    }

    private var emptyContent: String? {
        switch model.phase {
        case .notRepository: return LeoChangesEmptyState.notARepository
        case .unavailable(let message): return message
        case .noWorkspace: return LeoChangesEmptyState.noWorkspace
        case .failed(let message): return message
        case .idle, .loading:
            guard model.files.isEmpty else { return nil }
            return model.isOffline ? LeoChangesOffline.title(machine: model.git.machineName) : "Loading\u{2026}"
        case .ready: return model.files.isEmpty ? "No changes." : nil
        }
    }

    /// The Changes header's checkbox; nil when the header isn't shown (outside Uncommitted).
    var stagingState: NSControl.StateValue? {
        guard isViewLoaded, !stagingHeader.isHidden else { return nil }
        return stagingCheckbox.state
    }

    /// The note under the header about files Leo can't stage; nil while hidden.
    var stagingNote: String? { isViewLoaded && !stagingNoteLabel.isHidden ? stagingNoteLabel.stringValue : nil }

    /// Each row's stage checkbox; nil where the row shows Viewed instead.
    var rowStageStates: [NSControl.StateValue?] { rows.indices.map { cell(at: $0)?.stageState } }

    /// The rows showing Open and Discard: only the selected one, in Uncommitted.
    /// The path of the highlighted row; nil with none.
    var selectedRowPath: String? { rows.indices.contains(table.selectedRow) ? rows[table.selectedRow].path : nil }

    var rowsOfferingDiscard: [Int] { rows.indices.filter { cell(at: $0)?.offersDiscard == true } }

    /// A row's Discard button, when it shows one: whether it can be pressed and what its tooltip says.
    func discardButton(row: Int) -> (isEnabled: Bool, toolTip: String?)? {
        guard let cell = cell(at: row), cell.offersDiscard else { return nil }
        return (cell.isDiscardEnabled, cell.discardToolTip)
    }

    /// The commit form, while it is shown.
    var commitForm: LeoCommitFormView? { isViewLoaded && !commitFormView.isHidden ? commitFormView : nil }

    private func cell(at row: Int) -> LeoChangesRowCell? {
        table.view(atColumn: 0, row: row, makeIfNecessary: true) as? LeoChangesRowCell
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

    /// The Changes header's checkbox: stages what is left, or unstages everything once all is staged.
    func toggleStaging() async {
        await model.git.toggleAll()
    }

    /// The selected row's Discard: asks first (as a sheet), then throws the file's changes away.
    func discard(row: Int) async {
        guard rows.indices.contains(row) else { return }
        let window = view.window
        await model.git.discard(rows[row].path) { [confirmDiscard] in await confirmDiscard($0, window) }
    }

    /// The form's Commit; a refusal's output (a hook's) goes to the failure sheet.
    func commitClickedInForm() async {
        await model.git.commit()
        showCommitFailure()
    }

    private func showCommitFailure() {
        guard let output = model.git.commitFailure else { return }
        model.git.dismissCommitFailure()
        presentCommitFailure(output, view.window)
    }

    @objc private func stagingCheckboxClicked(_ sender: Any?) {
        Task { await toggleStaging() }
    }

    @objc private func stageAllClicked(_ sender: Any?) {
        Task { await model.git.stageAll() }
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
        moreLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        moreLabel.isBordered = false
        moreLabel.contentTintColor = .secondaryLabelColor
        moreLabel.alignment = .center
        moreLabel.target = self
        moreLabel.action = #selector(showAllPressed)
        moreLabel.setAccessibilityLabel("Show all files")
        moreLabel.isHidden = true

        let separator = NSBox()
        separator.boxType = .separator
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

        stagingCheckbox.allowsMixedState = true
        stagingCheckbox.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        stagingCheckbox.target = self
        stagingCheckbox.action = #selector(stagingCheckboxClicked(_:))
        stagingCheckbox.setAccessibilityLabel("Stage all changes")
        stageAllButton.isBordered = false
        stageAllButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        stageAllButton.contentTintColor = .controlAccentColor
        stageAllButton.target = self
        stageAllButton.action = #selector(stageAllClicked(_:))
        stagingNoteLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1)
        stagingNoteLabel.textColor = .secondaryLabelColor
        stagingNoteLabel.toolTip = LeoHunkActions.lossyPathReason
        stagingNoteLabel.lineBreakMode = .byTruncatingTail
        stagingNoteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let headerRow = NSStackView(views: [stagingCheckbox, NSView(), stageAllButton])
        headerRow.orientation = .horizontal
        stagingHeader.setViews([headerRow, stagingNoteLabel], in: .leading)
        stagingHeader.orientation = .vertical
        stagingHeader.alignment = .leading
        stagingHeader.spacing = 1
        stagingHeader.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 2, right: 10)
        headerRow.widthAnchor.constraint(equalTo: stagingHeader.widthAnchor, constant: -22).isActive = true
        commitFormView.onSummaryChange = { [weak self] in self?.model.git.summary = $0 }
        commitFormView.onDetailsChange = { [weak self] in self?.model.git.details = $0 }
        commitFormView.onCommit = { [weak self] in Task { await self?.commitClickedInForm() } }

        let content = NSStackView(views: [scopeCard, summary, stagingHeader, scrollView, moreLabel, emptyLabel, separator, footer, commitFormView])
        content.orientation = .vertical
        content.spacing = 0
        content.alignment = .width
        content.setCustomSpacing(8, after: scopeCard)
        content.edgeInsets = NSEdgeInsets(top: 4, left: 0, bottom: 0, right: 0)
        content.setAccessibilityLabel("Changes")
        // `.width` alignment alone leaves rows at their own widths, right-aligned, once the footer is hidden.
        NSLayoutConstraint.activate(content.arrangedSubviews.map { $0.widthAnchor.constraint(equalTo: content.widthAnchor) })
        view = content
        sync()
    }

    /// Makes the views match the model: the card, summary, rows and footer.
    func sync() {
        guard isViewLoaded else { return }
        let card = LeoScopeCardModel(scope: model.scope, set: model.changeSet)
        scopeCard.show(title: card.title, subtitle: model.cachedSubtitle ?? card.subtitle)
        let summary = LeoChangesSummary(model: model)
        if let loading = loadingSummaryText {
            // 08c: the totals aren't known until the diffs are in.
            countsLabel.stringValue = loading
            countsLabel.setAccessibilityLabel(loading)
            viewedLabel.stringValue = ""
        } else {
            let counts = NSMutableAttributedString(string: "\(summary.fileCount) \(summary.fileCount == 1 ? "file" : "files") ")
            counts.append(NSAttributedString(string: "+\(summary.additions)", attributes: [.foregroundColor: NSColor.systemGreen]))
            counts.append(NSAttributedString(string: " "))
            counts.append(NSAttributedString(string: "\u{2212}\(summary.deletions)", attributes: [.foregroundColor: NSColor.systemRed]))
            countsLabel.attributedStringValue = counts
            countsLabel.setAccessibilityLabel(summary.countsText)
            viewedLabel.stringValue = summary.viewedText
        }
        let more = model.fileLimit.moreText
        moreLabel.title = more ?? ""
        moreLabel.isHidden = more == nil

        syncList()

        let empty = emptyContent
        emptyLabel.stringValue = empty ?? ""
        emptyLabel.isHidden = empty == nil
        scrollView.isHidden = empty != nil
        let text = footerContent
        footerLabel.stringValue = text ?? ""
        footer.isHidden = text == nil
        syncGit()
    }

    private struct ShownList: Equatable {
        var rows: [LeoChangesRowModel]
        var selected: String?
        var isBusy: Bool
    }

    /// The rows and their selection, reloaded only when something they show changed.
    private func syncList() {
        let list = ShownList(rows: LeoChangesRowModel.rows(for: model), selected: model.selectedPath, isBusy: model.git.isBusy)
        guard list != shownList else { return }
        let selectionMoved = list.selected != shownList?.selected
        shownList = list
        rows = list.rows
        isSyncing = true
        tableReloads += 1
        table.reloadData()
        if let selected = list.selected, let index = rows.firstIndex(where: { $0.path == selected }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
            // The file picked elsewhere (the diff header, a menu key) may be off screen.
            if selectionMoved { table.scrollRowToVisible(index) }
        } else {
            table.deselectAll(nil)
        }
        isSyncing = false
    }

    /// Uncommitted's header and commit form; hidden in every other scope.
    private func syncGit() {
        let git = model.git
        let isUncommitted = model.scope == .uncommitted
        let overall = isUncommitted ? git.overallStage : nil
        stagingHeader.isHidden = !isUncommitted || model.files.isEmpty
        stagingCheckbox.state = Self.checkboxState(overall)
        stagingCheckbox.isEnabled = !git.isBusy && overall != nil
        stageAllButton.isEnabled = !git.isBusy && overall != nil && overall != .staged
        let note = git.unstageableNote
        stagingNoteLabel.stringValue = note ?? ""
        stagingNoteLabel.isHidden = note == nil
        commitFormView.isHidden = !isUncommitted || model.files.isEmpty
        guard !commitFormView.isHidden else { return }
        commitFormView.show(LeoCommitFormView.Content(
            summary: git.summary, details: git.details, scopeLine: git.commitScopeLine, note: git.workingNote,
            error: git.actionError, disabledReason: git.commitDisabledReason, isBusy: git.isBusy))
    }

    static func checkboxState(_ stage: LeoFileStageState?) -> NSControl.StateValue {
        switch stage {
        case .staged: .on
        case .partly: .mixed
        case .unstaged, nil: .off
        }
    }

    // MARK: Scope menu

    private func showScopeMenu(from card: NSView) {
        Task { @MainActor [weak self, weak card] in
            guard let self, let card else { return }
            let choices = await model.scopeChoices()
            let menu = makeScopeMenu(commits: choices.commits, branches: choices.branches)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: card.bounds.height + 4), in: card)
        }
    }

    /// The Compare menu as it opens now, for tests and the capture fixture.
    func makeScopeMenu(commits: [LeoGitCommit], branches: [String]) -> NSMenu {
        let input = LeoScopeMenuModel.Input(
            scope: model.scope, set: model.changeSet, allChangesCount: model.allChangesCount, uncommittedCount: model.gitBadges.count,
            commits: commits, branches: branches, hideWhitespace: model.hideWhitespace, collapsesUnchanged: model.collapsesUnchanged,
            mergeBase: model.knownMergeBase, base: model.knownBase, turns: model.turnList)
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
        cell.show(rows[row], isSelected: rows[row].path == model.selectedPath, isBusy: model.git.isBusy)
        cell.onToggleViewed = { [weak self] path in self?.model.toggleViewed(path) }
        cell.onToggleStage = { [weak self] path in Task { await self?.model.git.toggle(path) } }
        cell.onOpen = { [weak self] path in self?.rowPane?.openChangedFile(path, line: nil) }
        cell.onDiscard = { [weak self] path in
            guard let self, let index = self.rows.firstIndex(where: { $0.path == path }) else { return }
            Task { await self.discard(row: index) }
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncing, rows.indices.contains(table.selectedRow) else { return }
        selectRow(table.selectedRow)
    }
}
