import AppKit
import Combine

/// A row's editor pane (B-273): its tabs, each with its own
/// `LeoEditorPaneViewController` (so undo, scroll and selection survive a
/// switch), and the tab strip once there are two or more. It collapses
/// its split item while no tab is open and expands it when one opens, but
/// takes focus only when the user asked (`LeoEditorTabs.focusRequest`): a
/// file opened in the background leaves focus where it is. When the tab
/// with focus goes, focus moves to the newly selected tab, or back to the
/// terminal once the last one closes.
///
/// While the row's agent has a browser (`rowPane.agentBrowser`), the strip
/// starts with a Browser item and the pane can show the browser
/// (`LeoAgentBrowserPaneViewController`) instead of the selected tab. The
/// browser appearing opens the pane like a background open: no focus taken.
///
/// A plugin view the user opened on the row's agent (`rowPane.pluginView`)
/// is a second leading item and, in front, takes the pane's content the same way.
///
/// The row's pinned Changes tab (`rowPane.isChangesOpen`) is the first item and, in front, takes the
/// pane's content the same way. It has no close button and Close All leaves it.
///
/// Docked (B-439), a strip shows only the panes on its edge (`dock`): the
/// Browser item, or the Files items (plugin view and files), or both.
final class LeoEditorTabsViewController: NSViewController {
    let tabs: LeoEditorTabs
    let tabBar = LeoEditorTabBar()
    /// The selected tab's view, once there is one.
    private(set) var shown: LeoEditorPaneViewController?
    /// The agent browser's view, while it is the pane's content.
    private(set) var shownBrowser: LeoAgentBrowserPaneViewController?
    /// The row's plugin view, while it is the pane's content.
    private(set) var shownPlugin: LeoPluginPaneViewController?
    /// The row's Changes tab, while it is the pane's content.
    private(set) var shownChanges: LeoChangesPaneViewController?
    private var changesView: LeoChangesPaneViewController?
    private let rowPane: LeoRowPane?
    private let headerTopInset: LeoToolbarInset?
    /// Which panes this strip shows and how its tabs move them; nil shows
    /// both, with no dock menu.
    private let dock: LeoPaneDockStripContext?
    private var tabViews: [ObjectIdentifier: LeoEditorPaneViewController] = [:]
    private var browserViews: [ObjectIdentifier: LeoAgentBrowserPaneViewController] = [:]
    private var pluginViews: [LeoPluginViewRef: LeoPluginPaneViewController] = [:]
    private var subscriptions: Set<AnyCancellable> = []
    private var documentSubscriptions: Set<AnyCancellable> = []

    /// Which editor group this strip is. A row's primary strip hosts the
    /// second group's strip beside its own while the row has one.
    private let group: LeoEditorGroup
    private let groupSplit = NSSplitView()
    /// Holds this group's content; the second group's view sits beside it.
    private let primaryHost = NSView()
    private var minimumWidthConstraint: NSLayoutConstraint?
    private(set) var secondaryStrip: LeoEditorTabsViewController?
    /// The second group's strip while the window doesn't show it (the agent
    /// browser or a plugin view in front): kept, like a row's own views, so
    /// its caret, scroll and undo are there when it comes back.
    private var parkedSecondaryStrip: LeoEditorTabsViewController?
    /// The divider is centred once the groups are in a window (a split
    /// position set before then is lost).
    private var needsEvenDivider = false
    /// Runs when one of this strip's tabs takes focus; the primary strip
    /// tells its row's pane by default.
    var onFocus: (() -> Void)?
    /// Runs when the last tab closed with focus in it: where focus goes
    /// next. The terminal by default.
    var onLastTabClosed: (() -> Void)?

    /// Binds right away, as the pane view does: a collapsed split item's
    /// view isn't loaded until it is shown.
    init(
        tabs: LeoEditorTabs, rowPane: LeoRowPane? = nil, headerTopInset: LeoToolbarInset? = nil, dock: LeoPaneDockStripContext? = nil,
        group: LeoEditorGroup = .primary
    ) {
        self.tabs = tabs
        self.rowPane = rowPane
        self.group = group
        self.headerTopInset = headerTopInset
        self.dock = dock
        super.init(nibName: nil, bundle: nil)
        tabBar.onSelect = { [weak self] index in self?.selectTab(at: index) }
        tabBar.onClose = { [weak self] index in self?.closeTab(at: index) }
        if let dock {
            tabBar.dockState = { [weak self] index in
                guard let pane = self?.dockPane(atStripIndex: index) else { return nil }
                return (pane, dock.edge(pane))
            }
            tabBar.onDock = { pane, edge in dock.move(pane, edge) }
            tabBar.onDragBegin = { dock.beginDrag($0) }
            tabBar.onDragEnd = { dock.endDrag() }
        }
        bind()
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = NSView()
        view.setAccessibilityElement(false)
        let minimumWidth = view.widthAnchor.constraint(greaterThanOrEqualToConstant: LeoEditorPaneViewController.minimumWidth)
        minimumWidth.constant *= CGFloat(secondaryStrip == nil ? 1 : 2)
        minimumWidth.isActive = true
        minimumWidthConstraint = minimumWidth
        // The groups sit in a plain split view: no delegate, so AppKit sizes
        // the panes itself, and the groups' own minimum widths bound the divider.
        groupSplit.isVertical = true
        groupSplit.dividerStyle = .thin
        groupSplit.translatesAutoresizingMaskIntoConstraints = false
        primaryHost.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(groupSplit)
        NSLayoutConstraint.activate([
            groupSplit.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            groupSplit.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            groupSplit.topAnchor.constraint(equalTo: view.topAnchor),
            groupSplit.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        groupSplit.addArrangedSubview(primaryHost)
        groupSplit.setHoldingPriority(Self.groupHoldingPriority, forSubviewAt: 0)
        if let shownChanges { embed(shownChanges) } else if let shownPlugin { embed(shownPlugin) } else if let shownBrowser { embed(shownBrowser) } else if let shown { embed(shown) }
        if let secondaryStrip { arrange(secondaryStrip) }
    }

    /// The groups' holding priorities, under every window-split pane's
    /// (`LeoSidebarSplitMetrics`: 250 for the terminal, up to 260). The
    /// groups' `NSSplitView` pins their widths at this priority; at or above
    /// the editor item's own 255 they outvote the window split, so the
    /// editor gives way before the terminal does and the sidebar's floor
    /// collapse never fires.
    static let groupHoldingPriority = NSLayoutConstraint.Priority(LeoSidebarSplitMetrics.detailHoldingPriority.rawValue - 1)

    /// Whether focus is in the pane, in either group.
    var hasFocus: Bool { ownHasFocus || secondaryStrip?.hasFocus == true }

    private var ownHasFocus: Bool { shown?.hasFocus ?? false }

    /// Focuses the focused group's selected tab's text.
    func focusText() {
        focusedGroupController.focusOwnText()
    }

    private func focusOwnText() {
        shown?.focusText()
    }

    /// The group that has focus: the second one's strip while the row's
    /// pane says so (and the window shows it), else this one.
    var focusedGroupController: LeoEditorTabsViewController {
        rowPane?.effectiveFocusedGroup == .secondary ? secondaryStrip ?? self : self
    }

    /// Focuses the agent browser's page, while the strip shows it (B-439).
    func focusBrowser() {
        shownBrowser?.pageSlot.focusPage()
    }

    /// The view of `tab`, made the first time it's asked for.
    func view(for tab: LeoEditorPaneModel) -> LeoEditorPaneViewController {
        let id = ObjectIdentifier(tab)
        if let view = tabViews[id] { return view }
        let view = LeoEditorPaneViewController(model: tab, headerTopInset: headerTopInset)
        view.recents = { [weak tabs] in tabs?.recents ?? [] }
        view.agentName = { [weak rowPane] in rowPane?.agentName() }
        view.onFocus = { [weak self] in self?.reportFocus() }
        view.onCompare = { [weak view] in view?.showMerge() }
        view.onSelectRecent = { [weak self] fileID in self?.openRecent(fileID) }
        view.onCloseRequest = { [weak self, weak tab] in
            guard let self, let tab else { return }
            close(tab)
        }
        tabViews[id] = view
        return view
    }

    // MARK: - Binding

    private func bind() {
        tabs.$tabs.map { _ in () }
            .merge(with: tabs.$selected.map { _ in () }, tabs.$recents.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &subscriptions)
        tabs.$focusRequest.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // The user asked for a file: it comes in front of the browser.
                self?.rowPane?.showEditor()
                self?.refresh()
                self?.focusOwnText()
            }
            .store(in: &subscriptions)
        rowPane?.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &subscriptions)
        // Closing Files lets go of a Changes tab that isn't in front.
        rowPane?.browser.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &subscriptions)
        // The Changes tab shows the changed-file count.
        rowPane?.changes?.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refreshStrip() }
            .store(in: &subscriptions)
    }

    /// The panes this strip shows now.
    var hostedPanes: Set<LeoDockPane> { dock?.hosts() ?? Set(LeoDockPane.allCases) }

    /// What the strip shows: the row's content as far as this strip hosts it.
    private var content: LeoRowPane.Content? {
        guard let rowPane else { return .editor }
        return rowPane.content(hosting: hostedPanes)
    }

    private var showsBrowser: Bool { content == .agentBrowser }

    /// The plugin view in front, if one is.
    private var frontPluginRef: LeoPluginViewRef? {
        guard case .plugin(let ref)? = content else { return nil }
        return ref
    }

    private var showsPlugin: Bool { frontPluginRef != nil }
    private var showsChanges: Bool { content == .changes }

    /// The Changes tab's pane, made the first time it's asked for and kept while another content is in front.
    private func changesPane(for model: LeoChangesModel) -> LeoChangesPaneViewController {
        if let changesView, changesView.model === model { return changesView }
        let content = rowPane?.changesContent(for: model) ?? LeoChangesPlaceholderViewController(model: model)
        let view = LeoChangesPaneViewController(model: model, content: content, headerTopInset: headerTopInset)
        changesView = view
        return view
    }

    /// The plugin view's pane, made the first time it's asked for.
    private func pluginPane(for ref: LeoPluginViewRef) -> LeoPluginPaneViewController? {
        if let view = pluginViews[ref] { return view }
        guard let host = rowPane?.pluginHost else { return nil }
        let view = LeoPluginPaneViewController(ref: ref, host: host, headerTopInset: headerTopInset)
        pluginViews[ref] = view
        return view
    }

    /// The browser's view, made the first time it's asked for.
    private func browserView(for source: any LeoAgentBrowserPaneSource) -> LeoAgentBrowserPaneViewController {
        let id = ObjectIdentifier(source)
        if let view = browserViews[id] { return view }
        let view = LeoAgentBrowserPaneViewController(source: source, headerTopInset: headerTopInset)
        browserViews[id] = view
        return view
    }

    /// Catches the views up with the tabs as they are now.
    private func refresh() {
        let current = tabs.tabs
        let live = Set(current.map(ObjectIdentifier.init))
        tabViews = tabViews.filter { live.contains($0.key) }
        let browserSource = rowPane?.agentBrowser
        let liveBrowsers = browserSource.map { [ObjectIdentifier($0)] } ?? []
        browserViews = browserViews.filter { liveBrowsers.contains($0.key) }
        // The open plugin view's pane is kept while a file or the browser is in front of it.
        pluginViews = pluginViews.filter { $0.key == rowPane?.pluginView }
        let nextPlugin = frontPluginRef.flatMap(pluginPane(for:))
        let nextBrowser = showsBrowser ? browserSource.map(browserView(for:)) : nil
        let next = content != .editor ? nil : tabs.selected.map(view(for:))
        let nextChanges = showsChanges ? rowPane?.changes.map(changesPane(for:)) : nil
        if rowPane?.changes == nil { changesView = nil }
        if next !== shown || nextBrowser !== shownBrowser || nextPlugin !== shownPlugin || nextChanges !== shownChanges {
            swap(to: next, browser: nextBrowser, plugin: nextPlugin, changes: nextChanges)
        }
        shown?.refreshChrome()
        observeDocuments(of: current)
        refreshStrip()
        syncSecondary()
        setLeoSplitItemCollapsed(!isPaneOpen, openingAtHalfWidth: true)
    }

    private func reportFocus() {
        if let onFocus { onFocus() } else { rowPane?.focus(group) }
    }

    // MARK: - Groups

    /// The second group this strip shows beside its own: only a row's
    /// primary strip, while it hosts Files' editor and the editor is in front.
    private var secondaryTabs: LeoEditorTabs? {
        guard group == .primary, hostedPanes.contains(.files), content == .editor,
              let side = rowPane?.secondary, side.isOpen else { return nil }
        return side
    }

    /// Catches the second group's strip up with the row's.
    private func syncSecondary() {
        let wanted = secondaryTabs
        if group == .primary, hostedPanes.contains(.files) {
            rowPane?.setSecondaryHidden(wanted == nil && rowPane?.secondary?.isOpen == true)
        }
        // A parked strip of a group the row no longer has is let go.
        if parkedSecondaryStrip?.tabs !== rowPane?.secondary { parkedSecondaryStrip = nil }
        guard secondaryStrip?.tabs !== wanted else { return }
        if let strip = secondaryStrip {
            groupSplit.removeArrangedSubview(strip.view)
            strip.view.removeFromSuperview()
            strip.removeFromParent()
            secondaryStrip = nil
            needsEvenDivider = false
            parkedSecondaryStrip = strip.tabs === rowPane?.secondary ? strip : nil
        }
        if let wanted {
            let strip = parkedSecondaryStrip?.tabs === wanted ? parkedSecondaryStrip : makeSecondaryStrip(for: wanted)
            parkedSecondaryStrip = nil
            if let strip {
                addChild(strip)
                secondaryStrip = strip
                if isViewLoaded {
                    arrange(strip)
                    // The new group's text isn't in the window's key view loop yet.
                    view.window?.leoRebuildKeyViewLoop()
                }
            }
        }
        minimumWidthConstraint?.constant = LeoEditorPaneViewController.minimumWidth * CGFloat(secondaryStrip == nil ? 1 : 2)
    }

    private func makeSecondaryStrip(for tabs: LeoEditorTabs) -> LeoEditorTabsViewController {
        let strip = LeoEditorTabsViewController(tabs: tabs, headerTopInset: headerTopInset, group: .secondary)
        strip.onFocus = { [weak rowPane] in rowPane?.focus(.secondary) }
        strip.onLastTabClosed = { [weak self] in self?.focusOwnText() }
        return strip
    }

    private func arrange(_ strip: LeoEditorTabsViewController) {
        strip.view.translatesAutoresizingMaskIntoConstraints = false
        groupSplit.addArrangedSubview(strip.view)
        groupSplit.setHoldingPriority(Self.groupHoldingPriority, forSubviewAt: 1)
        needsEvenDivider = true
        view.needsLayout = true
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        centreDividerIfNeeded()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.needsLayout = true
    }

    /// Half and half the first time two groups are in a window.
    private func centreDividerIfNeeded() {
        guard needsEvenDivider, secondaryStrip != nil, groupSplit.window != nil, groupSplit.bounds.width > 0,
              groupSplit.arrangedSubviews.count == 2 else { return }
        needsEvenDivider = false
        groupSplit.setPosition((groupSplit.bounds.width - groupSplit.dividerThickness) / 2, ofDividerAt: 0)
    }

    private func observeDocuments(of current: [LeoEditorPaneModel]) {
        documentSubscriptions = Set(current.compactMap { tab in
            tab.document?.objectWillChange
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.refreshStrip() }
        })
    }

    private func refreshStrip() {
        let selected = content != .editor ? nil : tabs.selected
        let files = !hostedPanes.contains(.files) ? [] : tabs.tabs.compactMap { tab -> LeoEditorTabBar.Item? in
            guard let fileID = tab.document?.fileID else { return nil }
            return LeoEditorTabBar.Item(
                title: LeoEditorHeaderView.title(for: fileID), toolTip: LeoEditorHeaderView.location(of: fileID),
                isDirty: tab.document?.isDirty == true, isSelected: tab === selected,
                hasWarning: tab.document.map { $0.diskState != .inSync } ?? false
            )
        }
        let changes = hasChangesItem
            ? [LeoEditorTabBar.Item(
                title: "Changes", toolTip: "Changes", isDirty: false, isSelected: showsChanges, isChanges: true,
                badge: (rowPane?.changes?.totals.fileCount).flatMap { $0 > 0 ? "\($0)" : nil })]
            : []
        let browser = hasBrowserItem
            ? [LeoEditorTabBar.Item(title: "Browser", toolTip: "Agent browser", isDirty: false, isSelected: showsBrowser, isBrowser: true)]
            : []
        let plugin = (hasPluginItem ? rowPane?.pluginView : nil).map {
            [LeoEditorTabBar.Item(
                title: $0.title, toolTip: "\($0.title), \($0.pluginName)", isDirty: false, isSelected: showsPlugin, pluginSymbol: $0.sfSymbol)]
        } ?? []
        let items = changes + browser + plugin + files
        tabBar.update(items)
        // A lone Browser or plugin item still shows: its close is the view's only one.
        tabBar.isHidden = items.count < 2 && pinnedCount == 0
    }

    // MARK: - Switching

    private func swap(
        to next: LeoEditorPaneViewController?, browser nextBrowser: LeoAgentBrowserPaneViewController?,
        plugin nextPlugin: LeoPluginPaneViewController?, changes nextChanges: LeoChangesPaneViewController?
    ) {
        let hadFocus = ownHasFocus
        let window = isViewLoaded ? view.window : nil
        if let shown {
            if shown.isViewLoaded { shown.view.removeFromSuperview() }
            shown.removeFromParent()
        }
        if let shownBrowser {
            if shownBrowser.isViewLoaded { shownBrowser.view.removeFromSuperview() }
            shownBrowser.removeFromParent()
        }
        if let shownPlugin {
            if shownPlugin.isViewLoaded { shownPlugin.view.removeFromSuperview() }
            shownPlugin.removeFromParent()
        }
        if let shownChanges {
            if shownChanges.isViewLoaded { shownChanges.view.removeFromSuperview() }
            shownChanges.removeFromParent()
        }
        // Another file is current now: its reload notice goes (decision 4).
        if let shown, shown !== next { shown.reloadPresenter.endBurst() }
        shown = next
        shownBrowser = nextBrowser
        shownPlugin = nextPlugin
        shownChanges = nextChanges
        if let nextChanges {
            addChild(nextChanges)
            if hadFocus { focusTerminal(in: window) }
            if isViewLoaded { embed(nextChanges) }
            return
        }
        if let nextPlugin {
            addChild(nextPlugin)
            if hadFocus { focusTerminal(in: window) }
            if isViewLoaded { embed(nextPlugin) }
            return
        }
        if let nextBrowser {
            addChild(nextBrowser)
            // Focus that was in a text tab goes to the terminal, as when its tab closes.
            if hadFocus { focusTerminal(in: window) }
            if isViewLoaded { embed(nextBrowser) }
            return
        }
        guard let next else {
            if hadFocus { focusTerminal(in: window) }
            return
        }
        addChild(next)
        guard isViewLoaded else { return }
        embed(next)
        next.onShown()
        if hadFocus { next.focusText() }
    }

    private func embed(_ browser: LeoAgentBrowserPaneViewController) {
        embedAuxiliary(browser, installTabBar: browser.install(tabBar:))
    }

    private func embed(_ changes: LeoChangesPaneViewController) {
        embedAuxiliary(changes, installTabBar: changes.install(tabBar:))
    }

    private func embed(_ plugin: LeoPluginPaneViewController) {
        embedAuxiliary(plugin, installTabBar: plugin.install(tabBar:))
    }

    private func embedAuxiliary(_ controller: NSViewController, installTabBar: (NSView) -> Void) {
        let paneView = controller.view
        installTabBar(tabBar)
        paneView.translatesAutoresizingMaskIntoConstraints = false
        primaryHost.addSubview(paneView)
        NSLayoutConstraint.activate([
            paneView.leadingAnchor.constraint(equalTo: primaryHost.leadingAnchor),
            paneView.trailingAnchor.constraint(equalTo: primaryHost.trailingAnchor),
            paneView.topAnchor.constraint(equalTo: primaryHost.topAnchor),
            paneView.bottomAnchor.constraint(equalTo: primaryHost.bottomAnchor),
        ])
    }

    private func embed(_ pane: LeoEditorPaneViewController) {
        let paneView = pane.view
        pane.install(tabBar: tabBar)
        paneView.translatesAutoresizingMaskIntoConstraints = false
        primaryHost.addSubview(paneView)
        NSLayoutConstraint.activate([
            paneView.leadingAnchor.constraint(equalTo: primaryHost.leadingAnchor),
            paneView.trailingAnchor.constraint(equalTo: primaryHost.trailingAnchor),
            paneView.topAnchor.constraint(equalTo: primaryHost.topAnchor),
            paneView.bottomAnchor.constraint(equalTo: primaryHost.bottomAnchor),
        ])
    }

    // MARK: - Actions

    /// Close Editor Tab: the selected tab, as its close button does.
    func closeSelectedTab() {
        // The Changes tab is pinned: there is nothing to close.
        if showsChanges { return }
        if showsPlugin {
            rowPane?.closePluginView()
            return
        }
        if showsBrowser {
            rowPane?.closeAgentBrowser()
            return
        }
        guard let selected = tabs.selected else { return }
        close(selected)
    }

    private var hasChangesItem: Bool { hostedPanes.contains(.files) && rowPane?.isChangesOpen == true }
    private var hasBrowserItem: Bool { hostedPanes.contains(.browser) && rowPane?.isAgentBrowserOpen == true }
    private var hasPluginItem: Bool { hostedPanes.contains(.files) && rowPane?.isPluginViewOpen == true }

    /// The leading strip items that aren't files: Changes first, then the Browser, then the plugin view.
    private enum Pinned { case changes, browser, plugin }
    private var pinned: [Pinned] { (hasChangesItem ? [.changes] : []) + (hasBrowserItem ? [.browser] : []) + (hasPluginItem ? [.plugin] : []) }
    private var pinnedCount: Int { pinned.count }

    /// The strip's index for a file tab: the pinned items come first.
    private var fileIndexOffset: Int { pinnedCount }

    /// The pane a strip item belongs to: the Browser item, or Files for the
    /// plugin view and the files.
    private func dockPane(atStripIndex index: Int) -> LeoDockPane? {
        guard index >= 0, index < pinnedCount + (hostedPanes.contains(.files) ? tabs.tabs.count : 0) else { return nil }
        return pinned.indices.contains(index) && pinned[index] == .browser ? .browser : .files
    }

    private func selectTab(at index: Int) {
        if pinned.indices.contains(index) {
            switch pinned[index] {
            // Alone in its strip it's already shown: putting it in front of the
            // row's content would take the plugin view out of the Files strip.
            case .changes: rowPane?.showChanges()
            case .browser: if hostedPanes.contains(.files) { rowPane?.showAgentBrowser() }
            case .plugin: rowPane?.frontPluginView()
            }
            return
        }
        let index = index - fileIndexOffset
        guard tabs.tabs.indices.contains(index) else { return }
        rowPane?.showEditor()
        tabs.select(tabs.tabs[index])
    }

    private func closeTab(at index: Int) {
        if pinned.indices.contains(index) {
            switch pinned[index] {
            // Changes is pinned: it has no close.
            case .changes: break
            case .browser: rowPane?.closeAgentBrowser()
            case .plugin: rowPane?.closePluginView()
            }
            return
        }
        let index = index - fileIndexOffset
        guard tabs.tabs.indices.contains(index) else { return }
        close(tabs.tabs[index])
    }

    /// The header's close button and ⌘W close the tab (asking first when
    /// it has unsaved edits); closing the last one gives focus back to the
    /// terminal beside the pane.
    private func close(_ tab: LeoEditorPaneModel) {
        let window = view.window
        Task { [weak self] in
            guard let self, await tabs.closeTab(tab, byUser: true), !tabs.isOpen else { return }
            if let onLastTabClosed { onLastTabClosed() } else { focusTerminal(in: window) }
        }
    }

    private func openRecent(_ fileID: LeoEditorFileID) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await tabs.open(fileID)
            } catch {
                LeoEditorAlerts.presentError(error, on: view.window)
            }
            // A failed open leaves the pop-up on the open file.
            shown?.refreshChrome()
        }
    }

    private func focusTerminal(in window: NSWindow?) {
        guard let controller = window?.windowController as? BaseTerminalController, let surface = controller.focusedSurface else { return }
        Ghostty.moveFocus(to: surface)
    }
}

extension LeoEditorTabsViewController: LeoRowPaneChild {
    var isPaneOpen: Bool {
        (hostedPanes.contains(.files) && (rowPane?.hasOpenEditors ?? tabs.isOpen)) || isChangesTabHoldingStripOpen || hasBrowserItem || hasPluginItem
    }

    /// The pinned Changes tab can't be closed, so it holds the strip open only while it is in front
    /// (Hide Changes then lets go of it) or Files is open beside it (a closed Files leaves the strip
    /// empty); it comes back with Files, still pinned.
    private var isChangesTabHoldingStripOpen: Bool {
        hasChangesItem && (content == .changes || rowPane?.browser.isOpen == true)
    }

    /// Back on screen (B-274): the selected tab's file may have changed.
    func onShown() {
        shown?.onShown()
        secondaryStrip?.onShown()
    }

    /// A pane moved (B-439): the strip shows what its edge hosts now.
    func dockDidChange() {
        refresh()
    }
}
