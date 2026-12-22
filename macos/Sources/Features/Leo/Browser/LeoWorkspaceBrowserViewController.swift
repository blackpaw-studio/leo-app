import AppKit
import Combine
import LeoKit

/// The window's workspace browser (B-005): a split item on the leading
/// edge of the editor pane, showing `LeoWorkspaceBrowserModel` as an
/// outline. It collapses its own split item while the browser is closed,
/// reloads whenever its window becomes key (never on a timer), and closes
/// on ⌘W while it has focus.
final class LeoWorkspaceBrowserViewController: NSViewController {
    static let minimumWidth: CGFloat = 180

    let model: LeoWorkspaceBrowserModel
    /// How far below the pane's top edge its header row starts, centred on
    /// the sidebar header's line under the toolbar; nil keeps the header's
    /// own row. See `LeoTitlebarInsets`.
    private let headerTopInset: LeoToolbarInset?
    let outlineView = LeoWorkspaceOutlineView()
    /// The row the browser belongs to; its Changes model and its navigator mode live there.
    private weak var rowPane: LeoRowPane?
    let modeSwitcher = LeoNavigatorModeSwitcher()
    /// The Changes mode's content, made the first time it is shown.
    private(set) var changesNavigator: LeoChangesNavigatorViewController?
    /// The Search mode's content, for the row's current search; made the first time it is shown.
    private(set) var searchNavigator: LeoSearchNavigatorViewController?
    private let filesScrollView = NSScrollView()
    private var contentStack: NSStackView?
    /// Where the mode lives for a browser with no row pane (tests, previews).
    private var localMode: LeoNavigatorMode = .files
    private var changesSubscription: AnyCancellable?
    private var modeSubscription: AnyCancellable?
    /// Escape: back to the terminal beside the browser.
    var onEscape: () -> Void = {}
    private let titleLabel = NSTextField(labelWithString: "")
    /// "Cached 4 min ago", beside the folder's name while its machine is down.
    private let cachedLabel = NSTextField(labelWithString: "")
    private let now: () -> Date
    private let footer = NSTextField(wrappingLabelWithString: "")
    private let footerBox = NSStackView()
    private let uploadProgress = NSProgressIndicator()
    /// The outline's items for what it shows now; during a sync, the ones
    /// shown before, reused so expansion and selection stick.
    private var items: [LeoWorkspaceItem: LeoWorkspaceOutlineItem] = [:]
    private var reusable: [LeoWorkspaceItem: LeoWorkspaceOutlineItem] = [:]
    private var childCache: [String: [LeoWorkspaceOutlineItem]] = [:]
    /// While the outline is being made to match the model, its expand and
    /// collapse callbacks aren't the user's.
    private var isSyncing = false
    private var subscriptions: Set<AnyCancellable> = []
    private var keyWindowObserver: NSObjectProtocol?

    /// Binds to the model right away, as the editor pane does: a collapsed
    /// split item's view isn't loaded until it is shown.
    init(
        model: LeoWorkspaceBrowserModel, rowPane: LeoRowPane? = nil, headerTopInset: LeoToolbarInset? = nil,
        now: @escaping () -> Date = { Date() }
    ) {
        self.now = now
        self.model = model
        self.rowPane = rowPane
        self.headerTopInset = headerTopInset
        super.init(nibName: nil, bundle: nil)
        onEscape = { [weak self] in self?.focusTerminal() }
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &subscriptions)
        observeKeyWindow()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let keyWindowObserver { NotificationCenter.default.removeObserver(keyWindowObserver) }
    }

    override func loadView() {
        configureOutline()
        let scrollView = filesScrollView
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let separator = NSBox()
        separator.boxType = .separator
        let (header, close) = makeHeader()
        modeSwitcher.badgeCountProvider = { [weak self] in self?.rowPane?.changes?.totals.fileCount ?? 0 }
        modeSwitcher.onSelect = { [weak self] in self?.setMode($0) }
        let stack = NSStackView(views: [header, separator, modeSwitcher, scrollView, makeFooter()])
        contentStack = stack
        modeSubscription = rowPane?.$navigatorMode.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncMode() }
        changesSubscription = rowPane?.changes?.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncMode() }
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .width
        stack.setHuggingPriority(.defaultLow, for: .vertical)
        stack.setAccessibilityLabel("Workspace files")
        if let headerTopInset {
            LeoTitlebarInsets.insetHeader(of: stack, inset: headerTopInset, centring: close).store(in: &subscriptions)
        }
        view = stack
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumWidth).isActive = true
        syncMode()
        // Not `sync()`: collapsing or expanding its own split item while the
        // split view is loading it throws in `NSSplitViewController`.
        showModel()
    }

    // MARK: - Mode

    /// What the navigator shows. The row keeps it, so a row's mode survives the window rebuilding its views.
    var mode: LeoNavigatorMode { rowPane?.navigatorMode ?? localMode }
    var isShowingFiles: Bool { isViewLoaded && !filesScrollView.isHidden }
    var isShowingChanges: Bool { changesNavigator.map { !$0.view.isHidden } ?? false }
    var isShowingSearch: Bool { searchNavigator.map { !$0.view.isHidden } ?? false }

    /// The modes this row offers: Files always, Changes where the row has a Changes model, Search
    /// where it has a workspace to search.
    private var availableModes: [LeoNavigatorMode] {
        var modes: [LeoNavigatorMode] = [.files]
        if rowPane?.changes != nil { modes.append(.changes) }
        if rowPane?.canSearch == true { modes.append(.search) }
        return modes
    }

    func setMode(_ newMode: LeoNavigatorMode) {
        guard availableModes.contains(newMode), newMode != mode else { return }
        if let rowPane { rowPane.setNavigatorMode(newMode) } else { localMode = newMode }
        syncMode()
    }

    /// Shows the content of the current mode and tells the switcher.
    private func syncMode() {
        guard isViewLoaded else { return }
        let shown = availableModes.contains(mode) ? mode : .files
        if shown == .changes, changesNavigator == nil, let changes = rowPane?.changes, let stack = contentStack {
            let navigator = LeoChangesNavigatorViewController(model: changes, rowPane: rowPane)
            addChild(navigator)
            stack.insertArrangedSubview(navigator.view, at: stack.arrangedSubviews.firstIndex(of: filesScrollView).map { $0 + 1 } ?? 3)
            navigator.view.setContentHuggingPriority(.defaultLow, for: .vertical)
            // As in the navigator itself: the stack's `.width` alignment doesn't size it to the pane.
            navigator.view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            changesNavigator = navigator
            #if DEBUG
            rowPane?.presentFixtureMenuHandler = { [weak navigator] in navigator?.presentFixtureMenu($0) }
            #endif
        }
        if shown == .search { installSearchNavigator() }
        filesScrollView.isHidden = shown != .files
        changesNavigator?.view.isHidden = shown != .changes
        searchNavigator?.view.isHidden = shown != .search
        modeSwitcher.update(modes: availableModes, selected: shown)
        view.setAccessibilityLabel(shown == .files ? "Workspace files" : shown.title)
    }

    /// Shows the row's search, replacing a navigator made for an earlier workspace.
    private func installSearchNavigator() {
        guard let search = rowPane?.projectSearch(), let stack = contentStack else { return }
        if let searchNavigator, searchNavigator.search === search.model { return }
        if let old = searchNavigator {
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        let navigator = LeoSearchNavigatorViewController(search: search.model, opener: search.opener, replace: search.replace)
        navigator.onReplaceAll = { [weak replace = search.replace] in
            replace?.run { replace in
                guard case .refused(let reason) = await replace.replaceAll() else { return }
                NSSound.beep()
                replace.show([reason])
            }
        }
        addChild(navigator)
        stack.insertArrangedSubview(navigator.view, at: stack.arrangedSubviews.firstIndex(of: filesScrollView).map { $0 + 1 } ?? 3)
        navigator.view.setContentHuggingPriority(.defaultLow, for: .vertical)
        searchNavigator = navigator
    }

    // MARK: - Focus and actions

    var hasFocus: Bool {
        guard let responder = view.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: view)
    }

    /// Selects the first row when nothing is, so the arrows work at once.
    /// A pane just shown may join its window only on the next layout, so
    /// a focus request that can't land yet is retried once, next turn.
    func focusList() {
        if isShowingChanges {
            changesNavigator?.focusList()
            return
        }
        if isShowingSearch {
            searchNavigator?.focusQuery()
            return
        }
        if outlineView.selectedRow < 0, let first = (0..<outlineView.numberOfRows).first(where: isSelectable) {
            outlineView.selectRowIndexes([first], byExtendingSelection: false)
        }
        if let window = view.window, window.makeFirstResponder(outlineView) { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = view.window else { return }
            window.makeFirstResponder(outlineView)
        }
    }

    /// Expands the folders above `path`, selects its row and scrolls to it.
    @discardableResult
    func reveal(path: String) async -> Bool {
        rowPane?.setNavigatorMode(.files)
        guard await model.reveal(path) else { return false }
        sync()
        restoreSelection([path], focused: path)
        guard outlineView.selectedRow >= 0, entry(atRow: outlineView.selectedRow)?.path == path else { return false }
        outlineView.scrollRowToVisible(outlineView.selectedRow)
        focusList()
        return true
    }

    /// ⌘W with focus in the browser closes it, not the terminal.
    @objc func close(_ sender: Any?) {
        closeBrowser()
    }

    // MARK: - Showing the model

    /// Makes the outline match the model: rows rebuilt, expanded folders
    /// expanded, the selected path kept selected.
    func sync() {
        setLeoSplitItemCollapsed(!model.isOpen)
        showModel()
        // A new workspace can add or drop Search.
        syncMode()
    }

    private func showModel() {
        titleLabel.stringValue = headerTitle
        let cached = model.cachedText(now: now())
        cachedLabel.stringValue = cached.map(LeoSFTPServerText.sanitized) ?? ""
        cachedLabel.isHidden = cached == nil
        let messages = [model.uploadError, model.downloadError, model.openError].compactMap { $0 }
        footer.stringValue = messages.joined(separator: "\n")
        footerBox.isHidden = messages.isEmpty
        let isUploadingToRoot = model.uploadDestination != nil && model.uploadDestination == model.root?.path
        uploadProgress.isHidden = !isUploadingToRoot && model.downloadsInFlight == 0
        uploadProgress.setAccessibilityLabel(isUploadingToRoot ? "Uploading files" : "Downloading files")
        guard isViewLoaded else { return }
        let selectedPaths = outlineView.selectedRowIndexes.compactMap { entry(atRow: $0)?.path }
        let focusedPath = entry(atRow: outlineView.selectedRow)?.path
        isSyncing = true
        defer { isSyncing = false }
        childCache = [:]
        reusable = items
        items = [:]
        outlineView.reloadData()
        expandShown(in: nil)
        reusable = [:]
        restoreSelection(selectedPaths, focused: focusedPath)
    }

    /// The workspace folder's name.
    var headerTitle: String {
        guard let root = model.root else { return "" }
        let name = root.path.map { ($0 as NSString).lastPathComponent } ?? root.agent
        return LeoSFTPServerText.sanitized(name.isEmpty ? "/" : name)
    }

    /// The header's "Cached N min ago"; nil while the machine is reachable.
    var cachedNote: String? { cachedLabel.isHidden ? nil : cachedLabel.stringValue }

    var footerMessage: String? { footerBox.isHidden ? nil : footer.stringValue }
    /// The header spinner: an upload to the workspace folder itself, or
    /// any download, is running.
    var isHeaderProgressVisible: Bool { !uploadProgress.isHidden }

    func isFolderUploadProgressVisible(atRow row: Int) -> Bool {
        guard row >= 0 else { return false }
        return (outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? LeoWorkspaceCellView)?.isUploading == true
    }

    func dropItem(atRow row: Int) -> LeoWorkspaceOutlineItem? {
        guard row >= 0 else { return nil }
        return outlineView.item(atRow: row) as? LeoWorkspaceOutlineItem
    }

    func validateFileDrop(_ pasteboard: NSPasteboard, proposedItem item: LeoWorkspaceOutlineItem?) -> NSDragOperation {
        guard !pasteboard.ghosttyFileURLs.isEmpty, model.root?.path != nil else { return [] }
        return .copy
    }

    @discardableResult
    func acceptFileDrop(_ pasteboard: NSPasteboard, proposedItem item: LeoWorkspaceOutlineItem?) -> Bool {
        let urls = pasteboard.ghosttyFileURLs
        guard !urls.isEmpty, let directory = item?.folderPath ?? model.root?.path else { return false }
        Task { await model.upload(urls, to: directory) }
        return true
    }

    /// What row `row` shows (for tests and accessibility).
    func title(ofRow row: Int) -> String? {
        guard row >= 0, let item = outlineView.item(atRow: row) as? LeoWorkspaceOutlineItem else { return nil }
        return item.title
    }

    /// Whether row `row` is dimmed (for tests).
    func isDimmed(row: Int) -> Bool {
        (outlineView.item(atRow: row) as? LeoWorkspaceOutlineItem)?.isDimmed ?? false
    }

    // MARK: - Helpers

    private func configureOutline() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.rowSizeStyle = .default
        outlineView.autoresizesOutlineColumn = false
        outlineView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.doubleAction = #selector(doubleClicked(_:))
        outlineView.onActivate = { [weak self] in self?.activateSelection() }
        outlineView.onEscape = { [weak self] in self?.onEscape() }
        outlineView.setAccessibilityLabel("Workspace files")
        outlineView.registerForDraggedTypes([.fileURL])
        // B-279: files drag out to Finder as copies (file promises), several
        // at once.
        outlineView.allowsMultipleSelection = true
        outlineView.setDraggingSourceOperationMask(.copy, forLocal: false)
    }

    /// The header row, and its close button.
    private func makeHeader() -> (row: NSView, close: NSView) {
        titleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        uploadProgress.style = .spinning
        uploadProgress.controlSize = .small
        uploadProgress.startAnimation(nil)
        uploadProgress.isHidden = true
        uploadProgress.setAccessibilityLabel("Uploading files")
        let reload = Self.button(symbol: "arrow.clockwise", label: "Reload Files", action: #selector(reloadClicked(_:)), target: self)
        let close = Self.button(symbol: "xmark", label: "Close Files", action: #selector(close(_:)), target: self)
        cachedLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        cachedLabel.textColor = .secondaryLabelColor
        cachedLabel.lineBreakMode = .byTruncatingTail
        cachedLabel.isHidden = true
        cachedLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [titleLabel, NSView(), cachedLabel, uploadProgress, reload, close])
        header.orientation = .horizontal
        header.spacing = 6
        header.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 8)
        return (header, close)
    }

    private func makeFooter() -> NSView {
        footer.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        footer.textColor = .secondaryLabelColor
        footer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let icon = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Error") ?? NSImage())
        icon.contentTintColor = .secondaryLabelColor
        let dismiss = Self.button(symbol: "xmark.circle", label: "Dismiss", action: #selector(dismissClicked(_:)), target: self)
        footerBox.setViews([icon, footer, dismiss], in: .leading)
        footerBox.orientation = .horizontal
        footerBox.alignment = .top
        footerBox.spacing = 6
        footerBox.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 8, right: 8)
        footerBox.isHidden = true
        return footerBox
    }

    private static func button(symbol: String, label: String, action: Selector, target: AnyObject) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: target, action: action)
        button.isBordered = false
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    private func outlineItem(_ item: LeoWorkspaceItem) -> LeoWorkspaceOutlineItem {
        if let existing = items[item] { return existing }
        let created = reusable[item] ?? LeoWorkspaceOutlineItem(item)
        items[item] = created
        return created
    }

    private func childItems(of item: LeoWorkspaceOutlineItem?) -> [LeoWorkspaceOutlineItem] {
        let folder = item?.folderPath ?? ""
        if let cached = childCache[folder] { return cached }
        let made = (item?.folderPath.map(model.items(in:)) ?? model.rootItems).map(outlineItem)
        childCache[folder] = made
        return made
    }

    private func expandShown(in parent: LeoWorkspaceOutlineItem?) {
        for child in childItems(of: parent) {
            guard let folder = child.folderPath else { continue }
            if model.isExpanded(folder) {
                outlineView.expandItem(child)
                expandShown(in: child)
            } else if outlineView.isItemExpanded(child) {
                outlineView.collapseItem(child)
            }
        }
    }

    /// Selects the rows still showing `paths`, the `focused` one selected
    /// last so it stays the row the keyboard acts on.
    private func restoreSelection(_ paths: [String], focused: String?) {
        let shown = items.reduce(into: [String: LeoWorkspaceOutlineItem]()) { shown, pair in
            if case let .entry(entry) = pair.key { shown[entry.path] = pair.value }
        }
        let row: (String) -> Int? = { path in
            shown[path].map { self.outlineView.row(forItem: $0) }.flatMap { $0 >= 0 ? $0 : nil }
        }
        let rows = IndexSet(paths.compactMap(row))
        guard !rows.isEmpty else { return outlineView.deselectAll(nil) }
        let focusedRow = focused.flatMap(row)
        outlineView.selectRowIndexes(focusedRow.map { rows.subtracting([$0]) } ?? rows, byExtendingSelection: false)
        if let focusedRow { outlineView.selectRowIndexes([focusedRow], byExtendingSelection: true) }
    }

    private func entry(atRow row: Int) -> LeoWorkspaceEntry? {
        guard row >= 0, let item = outlineView.item(atRow: row) as? LeoWorkspaceOutlineItem,
              case let .entry(entry) = item.item else { return nil }
        return entry
    }

    private func isSelectable(_ row: Int) -> Bool { entry(atRow: row) != nil }

    private func activateSelection() {
        guard let item = outlineView.item(atRow: outlineView.selectedRow) as? LeoWorkspaceOutlineItem,
              case let .entry(entry) = item.item else { return }
        guard entry.isFolder else {
            // ⌥-click (or ⌥↩) opens beside the editor you're in.
            let toSide = NSApp.currentEvent?.modifierFlags.contains(.option) == true
            Task { await model.openFile(entry.path, toSide: toSide) }
            return
        }
        if outlineView.isItemExpanded(item) {
            outlineView.collapseItem(item)
        } else {
            outlineView.expandItem(item)
        }
    }

    @objc private func doubleClicked(_ sender: Any?) {
        let row = outlineView.clickedRow
        guard row >= 0 else { return }
        outlineView.selectRowIndexes([row], byExtendingSelection: false)
        activateSelection()
    }

    @objc private func reloadClicked(_ sender: Any?) {
        Task { await model.reload() }
    }

    @objc private func dismissClicked(_ sender: Any?) {
        model.dismissOpenError()
        model.dismissUploadError()
        model.dismissDownloadError()
    }

    private func closeBrowser() {
        let hadFocus = hasFocus
        Task { [weak self] in
            await self?.model.close()
            if hadFocus { self?.focusTerminal() }
        }
    }

    private func focusTerminal() {
        guard let controller = view.window?.windowController as? BaseTerminalController, let surface = controller.focusedSurface else { return }
        Ghostty.moveFocus(to: surface)
    }

    /// No timers: the workspace is listed again when the window becomes
    /// key, and on Reload.
    private func observeKeyWindow() {
        keyWindowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, self.isViewLoaded, let window = self.view.window, notification.object as? NSWindow === window,
                      self.model.isOpen else { return }
                Task { await self.model.reload() }
            }
        }
    }
}

extension LeoWorkspaceBrowserViewController: LeoRowPaneChild {
    var isPaneOpen: Bool { model.isOpen }

    /// Back on screen (B-274): listed again, as becoming key does.
    func onShown() {
        guard model.isOpen else { return }
        Task { await model.reload() }
    }
}

// MARK: - NSOutlineViewDataSource, NSOutlineViewDelegate

extension LeoWorkspaceBrowserViewController: NSOutlineViewDataSource, NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        childItems(of: item as? LeoWorkspaceOutlineItem).count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        childItems(of: item as? LeoWorkspaceOutlineItem)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? LeoWorkspaceOutlineItem)?.folderPath != nil
    }

    /// A file row drags out as a file promise; folders (out of scope) and
    /// placeholder rows don't drag.
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let item = item as? LeoWorkspaceOutlineItem, case let .entry(entry) = item.item, !entry.isFolder else { return nil }
        return LeoWorkspaceFilePromise(entry: entry, model: model)
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        guard let item = item as? LeoWorkspaceOutlineItem, case .entry = item.item else { return false }
        return true
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? LeoWorkspaceOutlineItem else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("LeoWorkspaceCell")
        let cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? LeoWorkspaceCellView ?? LeoWorkspaceCellView(identifier: identifier)
        cell.show(
            item, isUploading: model.uploadDestination.map { item.folderPath == $0 } ?? false, badge: item.filePath.flatMap(model.badge(forFile:)),
            hasChangesBelow: item.folderPath.map(model.hasChanges(inFolder:)) ?? false)
        return cell
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        validateDrop info: any NSDraggingInfo,
        proposedItem item: Any?,
        proposedChildIndex index: Int
    ) -> NSDragOperation {
        let proposed = item as? LeoWorkspaceOutlineItem
        guard validateFileDrop(info.draggingPasteboard, proposedItem: proposed) == .copy else { return [] }
        let folder = proposed?.folderPath
        outlineView.setDropItem(folder == nil ? nil : item, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return .copy
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        acceptDrop info: any NSDraggingInfo,
        item: Any?,
        childIndex index: Int
    ) -> Bool {
        acceptFileDrop(info.draggingPasteboard, proposedItem: item as? LeoWorkspaceOutlineItem)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard !isSyncing, let folder = (notification.userInfo?["NSObject"] as? LeoWorkspaceOutlineItem)?.folderPath else { return }
        Task { await model.expand(folder) }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !isSyncing, let folder = (notification.userInfo?["NSObject"] as? LeoWorkspaceOutlineItem)?.folderPath else { return }
        model.collapse(folder)
    }
}

/// `NSOutlineView` needs items with identity; one per row the model shows,
/// kept across syncs so expansion and selection stick.
final class LeoWorkspaceOutlineItem: NSObject {
    let item: LeoWorkspaceItem

    init(_ item: LeoWorkspaceItem) {
        self.item = item
    }

    var folderPath: String? {
        guard case let .entry(entry) = item, entry.isFolder else { return nil }
        return entry.path
    }

    /// A hidden entry, shown dimmed like Finder shows it (only listed at
    /// all while hidden files are shown).
    var isDimmed: Bool {
        guard case let .entry(entry) = item else { return false }
        return entry.isHidden
    }

    /// The path of a file row (not a folder, not a placeholder).
    var filePath: String? {
        guard case let .entry(entry) = item, !entry.isFolder else { return nil }
        return entry.path
    }

    var title: String {
        switch item {
        case let .entry(entry): entry.displayName
        case .loading: "Loading…"
        case let .message(_, text): text
        }
    }
}

/// A row: icon and name, or a quiet placeholder or message.
final class LeoWorkspaceCellView: NSTableCellView {
    /// A hidden entry's icon, faded like its name.
    private static let dimmedIconAlpha: CGFloat = 0.5
    private let progress = NSProgressIndicator()
    private let badgeLabel = NSTextField(labelWithString: "")
    private let folderDot = NSView()
    private(set) var isUploading = false
    /// The git letter after the name, nil without one.
    var badgeLetter: String? { badgeLabel.isHidden ? nil : badgeLabel.stringValue }
    /// A folder holding a changed file shows a dot.
    var showsFolderDot: Bool { !folderDot.isHidden }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        let image = NSImageView()
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingMiddle
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        badgeLabel.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .semibold)
        badgeLabel.isHidden = true
        badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        folderDot.wantsLayer = true
        folderDot.layer?.backgroundColor = NSColor.systemOrange.cgColor
        folderDot.layer?.cornerRadius = 3
        folderDot.isHidden = true
        folderDot.setAccessibilityElement(false)
        for view in [image, progress, text, badgeLabel, folderDot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            progress.centerXAnchor.constraint(equalTo: image.centerXAnchor),
            progress.centerYAnchor.constraint(equalTo: image.centerYAnchor),
            progress.widthAnchor.constraint(equalToConstant: 16),
            progress.heightAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 5),
            text.trailingAnchor.constraint(lessThanOrEqualTo: badgeLabel.leadingAnchor, constant: -4),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            badgeLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            folderDot.centerXAnchor.constraint(equalTo: badgeLabel.centerXAnchor),
            folderDot.centerYAnchor.constraint(equalTo: centerYAnchor),
            folderDot.widthAnchor.constraint(equalToConstant: 6),
            folderDot.heightAnchor.constraint(equalToConstant: 6),
        ])
        imageView = image
        textField = text
    }

    required init?(coder: NSCoder) { nil }

    func show(_ item: LeoWorkspaceOutlineItem, isUploading: Bool, badge: LeoGitBadge? = nil, hasChangesBelow: Bool = false) {
        self.isUploading = isUploading
        badgeLabel.isHidden = badge == nil
        badgeLabel.stringValue = badge?.letter ?? ""
        badgeLabel.textColor = Self.color(for: badge)
        folderDot.isHidden = !hasChangesBelow
        textField?.stringValue = item.title
        let symbol: String?
        switch item.item {
        case let .entry(entry): symbol = isUploading ? nil : (entry.isFolder ? "folder" : "doc")
        case .loading: symbol = nil
        case .message: symbol = "exclamationmark.triangle"
        }
        imageView?.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        if isUploading {
            progress.startAnimation(nil)
        } else {
            progress.stopAnimation(nil)
        }
        imageView?.contentTintColor = item.folderPath != nil ? .controlAccentColor : .secondaryLabelColor
        imageView?.alphaValue = item.isDimmed ? Self.dimmedIconAlpha : 1
        if case .entry = item.item {
            textField?.textColor = item.isDimmed ? .secondaryLabelColor : .labelColor
            textField?.font = .systemFont(ofSize: NSFont.systemFontSize)
        } else {
            textField?.textColor = .secondaryLabelColor
            textField?.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        }
        let status = badge.map { ", \($0.accessibilityName)" } ?? (hasChangesBelow ? ", has changes" : "")
        setAccessibilityLabel(item.title + status)
    }

    private static func color(for badge: LeoGitBadge?) -> NSColor {
        switch badge {
        case .added, .untracked: .systemGreen
        case .deleted: .systemRed
        case .renamed: .systemPurple
        case .modified, nil: .systemOrange
        }
    }
}
