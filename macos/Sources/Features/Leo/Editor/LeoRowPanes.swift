import AppKit
import Combine
import Foundation
import LeoKit
import OSLog

/// The sidebar row a window's editor and browser belong to (B-274): an
/// agent (by host, name and dispatch, not by what it last reported), a
/// terminal row's shell, or the window's start screen.
enum LeoRowKey: Hashable, Sendable {
    case agent(host: LeoHostID, name: String, dispatchID: String?)
    case terminal(UUID)
    case startScreen

    static func agent(_ identity: LeoAgentIdentity) -> Self {
        .agent(host: identity.host, name: identity.name, dispatchID: identity.dispatchID)
    }

    var host: LeoHostID? {
        guard case .agent(let host, _, _) = self else { return nil }
        return host
    }

    /// Whether this row is the agent a plugin view was opened on (by host and
    /// name; a dispatch id is not part of what the plugin knows).
    func isAgent(_ agent: LeoPluginAgentRef) -> Bool {
        guard case .agent(let host, let name, _) = self else { return false }
        return host.displayName == agent.machine && name == agent.name
    }
}

/// One row's editor tabs, workspace browser and, while its agent has one,
/// the agent's web browser. The workspace browser opens files in this row's
/// editor, never another's. The editor pane shows one of three contents: the
/// editor tabs, the agent browser, or a plugin view (`content`).
@MainActor final class LeoRowPane: ObservableObject {
    enum Content: Equatable {
        case editor
        case agentBrowser
        case plugin(LeoPluginViewRef)
        /// The pinned Changes tab.
        case changes
    }

    /// The primary editor group. A second one (`secondary`) sits beside it
    /// while Open to the Side has one; both share `tabs.store`.
    let tabs: LeoEditorTabs
    let browser: LeoWorkspaceBrowserModel
    /// The editor group beside the primary, while it has tabs (engine spec:
    /// at most two groups per row).
    @Published private(set) var secondary: LeoEditorTabs?
    /// The group tab commands and a plain open act on: the one the user last
    /// focused or opened to the side in.
    @Published private(set) var focusedGroup: LeoEditorGroup = .primary
    /// The window hosts this row's editor but does not show the second group
    /// (the agent browser or a plugin view is in front). Reported by the
    /// strip that hosts the groups; shown until it says otherwise.
    @Published private(set) var isSecondaryHidden = false
    /// The row's Changes review, for an agent row (wired by `LeoRowPanes`); nil for any other.
    var changes: LeoChangesModel? {
        didSet { if changes !== oldValue { observeChanges() } }
    }
    /// The row's watch on its open files, for an agent's edits (wired by `LeoRowPanes`); stopped when the row releases.
    var fileWatcher: LeoOpenFileWatcher?
    /// Fires when `isOnScreen` flips, so the file watcher can re-read which documents are shown.
    let onScreenChanges = PassthroughSubject<Void, Never>()
    /// Quick Open's file list for the workspace the browser shows (`LeoWindowSession.makeQuickOpenController`).
    var quickOpenCache: LeoQuickOpenFileCache?
    var quickOpenScope: LeoQuickOpenScope?
    /// Builds the row's project search for the workspace its browser shows (wired by `LeoRowPanes`).
    var makeSearch: (@MainActor (LeoRowPane) -> LeoRowSearch?)?
    /// The row's project search, for `search.scope` (`projectSearch()` makes and replaces it).
    var search: LeoRowSearch?
    /// The row's agent as its sidebar row names it (the reload notice and
    /// annotation, plan decision 12); nil for a row that isn't an agent's.
    var agentName: @MainActor () -> String? = { nil }
    /// What the navigator shows; kept here so it outlives the views that show it.
    @Published private(set) var navigatorMode: LeoNavigatorMode = .files
    /// The Changes tab exists (it is made the first time it is shown) and stays: it can't be closed.
    @Published private(set) var isChangesOpen = false
    @Published private var showsChanges = false
    /// Makes the Changes tab's content: the diff of the navigator's file, wired by `LeoRowPanes`
    /// (a plain summary for a pane made on its own).
    var makeChangesContent: @MainActor (LeoChangesModel) -> NSViewController = { LeoChangesPlaceholderViewController(model: $0) }
    /// The Changes tab's content, made once and closed when the row releases.
    private var changesContent: NSViewController?
    /// The row is the one the window shows (a pane on its own is); Changes polls only while it is on screen.
    private(set) var isOnScreen = true
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")
    #if DEBUG
    /// Set by the shown navigator; the `LEO_CHANGES_FIXTURE` capture pops its menus through it.
    var presentFixtureMenuHandler: (@MainActor (LeoChangesFixtureSpec.Menu) -> Void)?
    #endif
    private var changesObservation: AnyCancellable?
    private var badgesObservation: AnyCancellable?
    /// The row's agent's browser while it has one.
    @Published private(set) var agentBrowser: (any LeoAgentBrowserPaneSource)?
    /// Asks whoever owns the browsers to close this row's (wired by `LeoRowPanes`).
    var requestCloseAgentBrowser: () -> Void = {}
    /// The user (or the lack of open files) put the browser in front of the editor.
    @Published private var showsAgentBrowser = false
    /// The plugin view the user opened on this row's agent, and whether it is in front.
    @Published private(set) var pluginView: LeoPluginViewRef?
    @Published private var showsPluginView = false
    /// What the plugin view reads its content from (wired by `LeoRowPanes`).
    var pluginHost: (any LeoPluginPaneHosting)?
    private var tabsSubscription: AnyCancellable?
    private var secondarySubscription: AnyCancellable?
    /// While the pane closes or releases its groups, the second one is
    /// never moved into the first.
    private var isTearingDown = false

    init(tabs: LeoEditorTabs, browser: LeoWorkspaceBrowserModel) {
        self.tabs = tabs
        self.browser = browser
        // The last file closing leaves the browser as the pane's content, and
        // it stays there when a file opens behind it -- unless a second
        // group is about to take the first's place.
        tabsSubscription = tabs.$tabs.sink { [weak self] tabs in
            guard tabs.isEmpty, self?.secondary?.isOpen != true, self?.agentBrowser != nil else { return }
            self?.showsAgentBrowser = true
        }
        tabs.onEmptied = { [weak self] byUser in self?.primaryDidEmpty(byUser: byUser) }
    }

    convenience init(makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess) {
        let tabs = LeoEditorTabs(makeAccess: makeAccess)
        // Files opens into the editor group that has focus; ⌥ opens to the side.
        let target = WeakPane()
        let browser = LeoWorkspaceBrowserModel(
            makeAccess: makeAccess,
            openFile: { try await (target.pane?.focused ?? tabs).open($0) },
            openFileToSide: { fileID in
                guard let pane = target.pane else { return try await tabs.open(fileID) }
                return try await pane.openToSide(fileID)
            })
        self.init(tabs: tabs, browser: browser)
        target.pane = self
    }

    /// What the browser's open closures reach their pane through: the pane
    /// is built after its browser.
    private final class WeakPane {
        weak var pane: LeoRowPane?
    }

    var isAgentBrowserOpen: Bool { agentBrowser != nil }
    var isPluginViewOpen: Bool { pluginView != nil }
    var content: Content {
        if let pluginView, showsPluginView { return .plugin(pluginView) }
        if isChangesOpen, showsChanges { return .changes }
        return agentBrowser != nil && showsAgentBrowser ? .agentBrowser : .editor
    }

    /// What a strip hosting `hosts` shows (B-439): the row's front content
    /// when the strip hosts it; otherwise its own -- Files' open files, else
    /// its plugin view; the Browser while it's open. Nil for nothing.
    func content(hosting hosts: Set<LeoDockPane>) -> Content? {
        let front = content
        let hostsFront = switch front {
        case .agentBrowser: hosts.contains(.browser)
        case .editor, .plugin, .changes: hosts.contains(.files)
        }
        if hostsFront { return front }
        if hosts.contains(.files) {
            if !hasOpenEditors, let pluginView { return .plugin(pluginView) }
            return .editor
        }
        return hosts.contains(.browser) && agentBrowser != nil ? .agentBrowser : nil
    }

    /// The agent started a browser. It comes to the front only when no file
    /// is open; otherwise it opens behind what the user is editing, as a file
    /// an agent surfaces does.
    func attachAgentBrowser(_ source: any LeoAgentBrowserPaneSource) {
        guard agentBrowser !== source else { return }
        agentBrowser = source
        showsAgentBrowser = !hasOpenEditors
    }

    func detachAgentBrowser() {
        guard agentBrowser != nil else { return }
        agentBrowser = nil
        showsAgentBrowser = false
    }

    func showAgentBrowser() {
        guard agentBrowser != nil else { return }
        showsAgentBrowser = true
        showsPluginView = false
        showsChanges = false
        updateChangesVisibility()
    }

    func showEditor() {
        showsAgentBrowser = false
        showsPluginView = false
        showsChanges = false
        updateChangesVisibility()
    }

    /// Puts the Changes tab in front, making it the first time. A row with no Changes model (a
    /// terminal, the start screen) has none.
    func showChanges() {
        guard let changes else { return }
        isChangesOpen = true
        showsChanges = true
        showsPluginView = false
        updateChangesVisibility()
        Task { await changes.open() }
    }

    /// The Changes tab's diff, once it was made (menu commands reach the diff through it).
    var changesDiffHost: LeoChangesDiffHostViewController? { changesContent as? LeoChangesDiffHostViewController }

    /// The Changes tab's content, made the first time it is asked for. One per row: a strip
    /// built again (the dock rearranged) shows the same diff, not a second one.
    func changesContent(for model: LeoChangesModel) -> NSViewController {
        if let changesContent { return changesContent }
        let made = makeChangesContent(model)
        changesContent = made
        return made
    }

    /// Open in Editor from the Changes tab: the repository-relative `path` in the focused group,
    /// at the 1-based `line`.
    func openChangedFile(_ path: String, line: Int?) {
        guard let changes, let root = changes.pathRoot else { return }
        let host = changes.dependencies.host
        showEditor()
        let group = focused
        Task {
            let open = await tabs.store.openDocument(path, under: root, host: host, makeAccess: tabs.makeAccess)
            let fileID = open?.fileID ?? LeoEditorFileID(host: host, path: (root as NSString).appendingPathComponent(path))
            do {
                _ = try await group.open(fileID, line: line)
            } catch {
                Self.logger.error("Open in Editor failed for \(path, privacy: .private): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Opens `document`'s file in a tab of the focused group without taking focus or the selection
    /// from the user (the diff is letting go of a buffer with unsaved edits). `false` when no tab
    /// holds it afterwards.
    func keepInBackgroundTab(_ document: LeoEditorDocument) async -> Bool {
        // A tab of either group holds it already: nothing to open.
        if groups.contains(where: { $0.tab(for: document.fileID)?.document === document }) { return true }
        let outcome = try? await focused.open(document.fileID, mode: .background)
        return outcome == .opened || outcome == .alreadyOpen
    }

    /// The agent's files and workspace, for opening the browser column from the diff (wired where
    /// the Changes model is made); nil while unknown.
    var browserContext: @MainActor () -> LeoEditorAgentContext? = { nil }

    /// The browser column is open and shows Changes.
    var isChangesFileListShown: Bool { navigatorMode == .changes && browser.isOpen }

    /// Emits as the column opens, closes or switches mode (the new values, not the stored ones).
    var changesFileListShown: AnyPublisher<Bool, Never> {
        Publishers.CombineLatest($navigatorMode, browser.$root)
            .map { mode, root in mode == .changes && root != nil }
            .eraseToAnyPublisher()
    }

    /// The diff header's file list button: opens the column in Changes mode, switches an open
    /// Files column to Changes, and closes the column when it already shows Changes.
    func toggleChangesFileList() async {
        if isChangesFileListShown {
            await browser.close()
            return
        }
        // Mode first, so the column opens on Changes rather than flashing Files.
        setNavigatorMode(.changes)
        if !browser.isOpen, let context = browserContext() { await browser.open(context) }
    }

    func setNavigatorMode(_ mode: LeoNavigatorMode) {
        guard navigatorMode != mode else { return }
        navigatorMode = mode
        updateChangesVisibility()
        if mode == .changes, let changes { Task { await changes.open() } }
    }

    /// The window shows (or stops showing) this row.
    func setOnScreen(_ onScreen: Bool) {
        guard isOnScreen != onScreen else { return }
        isOnScreen = onScreen
        changes?.setOnScreen(onScreen)
        onScreenChanges.send()
        updateChangesVisibility()
    }

    /// The model's status poll runs only while its navigator or tab is on screen.
    /// `browserIsOpen` is given by the browser's own change notification, which fires before `browser.isOpen` flips.
    func updateChangesVisibility(browserIsOpen: Bool? = nil) {
        let shown = isOnScreen && ((navigatorMode == .changes && (browserIsOpen ?? browser.isOpen)) || content == .changes)
        changes?.setVisible(shown)
    }

    /// The Changes model starts reading as soon as the row has a workspace, so the Files navigator's
    /// badges and the toolbar's totals are there before anyone opens Changes.
    private func observeChanges() {
        guard let changes else {
            badgesObservation = nil
            changesObservation = nil
            return
        }
        changes.setOnScreen(isOnScreen)
        badgesObservation = Publishers.CombineLatest3(changes.$gitBadges, changes.$rootPrefix, browser.$root)
            .sink { [weak self] badges, prefix, root in
                let keyed = root?.path.map { LeoGitBadgeKeys.absolute(badges, browserRoot: $0, prefix: prefix) } ?? [:]
                self?.browser.setGitBadges(keyed)
            }
        changesObservation = browser.$root
            .removeDuplicates()
            .sink { [weak self] root in
                self?.updateChangesVisibility(browserIsOpen: root != nil)
                guard root != nil, let changes = self?.changes else { return }
                Task { await changes.open() }
            }
    }

    /// Puts `ref` in front, replacing any plugin view this pane had open.
    func showPluginView(_ ref: LeoPluginViewRef) {
        pluginView = ref
        showsPluginView = true
        updateChangesVisibility()
    }

    /// Brings the open plugin view back in front (its strip item).
    func frontPluginView() {
        if pluginView != nil { showsPluginView = true }
        updateChangesVisibility()
    }

    func closePluginView() {
        pluginView = nil
        showsPluginView = false
        updateChangesVisibility()
    }

    /// Closes the browser (the Browser tab's close, the toolbar's); its data store stays.
    func closeAgentBrowser() {
        requestCloseAgentBrowser()
        detachAgentBrowser()
    }

    /// Every editor group, the primary first.
    var groups: [LeoEditorTabs] { [tabs] + (secondary.map { [$0] } ?? []) }
    /// The group that has focus, as far as the window shows it: the second
    /// group's focus is the row's only while that group is on screen, so tab
    /// commands and Files never act on a group nobody can see.
    var effectiveFocusedGroup: LeoEditorGroup {
        focusedGroup == .secondary && secondary != nil && !isSecondaryHidden ? .secondary : .primary
    }

    /// The group tab commands act on.
    var focused: LeoEditorTabs { effectiveFocusedGroup == .secondary ? secondary ?? tabs : tabs }

    /// The strip hosting the groups tells whether it shows the second one.
    func setSecondaryHidden(_ hidden: Bool) {
        if isSecondaryHidden != hidden { isSecondaryHidden = hidden }
    }
    /// Every tab of every group, for the gate.
    var editors: [LeoEditorPaneModel] { groups.flatMap(\.tabs) }

    /// Any group has a file open.
    var hasOpenEditors: Bool { groups.contains(where: \.isOpen) }
    var isOpen: Bool { hasOpenEditors || browser.isOpen }
    /// Any of its tabs has unsaved edits.
    var hasUnsavedEdits: Bool { groups.contains(where: \.hasUnsavedEdits) }

    // MARK: - Groups

    /// The user focused `group` (its text took focus).
    func focus(_ group: LeoEditorGroup) {
        let next: LeoEditorGroup = group == .secondary && secondary == nil ? .primary : group
        if focusedGroup != next { focusedGroup = next }
    }

    /// Open to the Side: opens `fileID` in the group beside the focused one,
    /// making the second group if the row has one only. With two groups it
    /// is the other group, never a third. That group takes focus. A file
    /// that can't open (the error is thrown) leaves no empty group behind.
    @discardableResult
    func openToSide(
        _ fileID: LeoEditorFileID, line: Int? = nil, column: Int? = nil,
        access: (@MainActor (LeoHostID) throws -> any LeoFileAccess)? = nil
    ) async throws -> LeoEditorOpenOutcome {
        let target: LeoEditorGroup = secondary == nil || focusedGroup == .primary ? .secondary : .primary
        let group = target == .secondary ? secondary ?? makeSecondary() : tabs
        let outcome: LeoEditorOpenOutcome
        do {
            outcome = try await group.open(fileID, line: line, column: column, access: access)
        } catch {
            dropEmptySecondary()
            throw error
        }
        dropEmptySecondary()
        if outcome != .cancelled { focus(target) }
        return outcome
    }

    /// Closes every tab of every group, the second group first, asking
    /// about each document with unsaved edits once. `false` on Cancel.
    func closeAll() async -> Bool {
        isTearingDown = true
        defer { isTearingDown = false }
        if let secondary, !(await secondary.closeAll()) { return false }
        return await tabs.closeAll()
    }

    private func makeSecondary() -> LeoEditorTabs {
        let group = tabs.makeSibling()
        group.onEmptied = { [weak self, weak group] _ in
            guard let self, let group, secondary === group else { return }
            removeSecondary()
        }
        // The user asking for a file in the second group brings the editor
        // in front, as the first group's does.
        secondarySubscription = group.$focusRequest.dropFirst().sink { [weak self] _ in self?.showEditor() }
        secondary = group
        return group
    }

    private func dropEmptySecondary() {
        if let secondary, !secondary.isOpen { removeSecondary() }
    }

    private func removeSecondary() {
        secondary?.retire(into: tabs)
        secondarySubscription = nil
        secondary = nil
        focusedGroup = .primary
    }

    /// The first group lost its last tab: the second takes its place, so a
    /// row with one group has it as the primary. Focus goes with the moved
    /// tabs only when the user closed the last one: a tab dropping out on its
    /// own never takes focus from wherever it is (the agent's terminal).
    private func primaryDidEmpty(byUser: Bool) {
        guard !isTearingDown, let side = secondary, side.isOpen else { return }
        side.retire(into: tabs)
        secondarySubscription = nil
        secondary = nil
        focusedGroup = .primary
        tabs.adopt(contentsOf: side, focusing: byUser)
    }

    /// Drops every tab's document without asking and closes the browser,
    /// releasing their file accesses (for a remote host, `sftp` processes).
    func release() async {
        isTearingDown = true
        defer { isTearingDown = false }
        changes?.stop()
        fileWatcher?.stop()
        fileWatcher = nil
        search?.close()
        search = nil
        // The diff's hold on its document goes before the tabs let theirs go.
        await (changesContent as? LeoChangesTabContent)?.close()
        // The tabs first: from here no open in flight adds one.
        if let secondary { await secondary.release() }
        await tabs.release()
        await browser.close()
    }
}

/// Which of a row's two editor groups.
enum LeoEditorGroup: Equatable, Sendable {
    case primary
    case secondary
}

/// A window's panes, one per row it has shown one for (B-274). The pane on
/// screen is the row the window last navigated to (`activate`); the others
/// keep their document, edits, scroll and browser expansion until their
/// row goes or the window closes. Independent of the live pool: evicting
/// a row's surface never touches its pane.
///
/// Nothing with unsaved edits goes without asking: `close` asks; a row
/// that goes without asking (its shell exited) keeps a dirty pane -- on the
/// start screen when it was on screen (`isStartScreenOrphan`), otherwise
/// held for window close or quit to ask about (`allEditors`).
@MainActor final class LeoRowPanes: ObservableObject {
    /// Presents the unsaved-changes prompt for `document`; `row` names its
    /// row when that pane isn't the one on screen.
    typealias Confirm = @MainActor (_ document: LeoEditorDocument, _ row: String?) async -> LeoUnsavedChangesChoice

    @Published private(set) var activeKey: LeoRowKey = .startScreen
    /// The pane on screen. Kept while its row goes, until the next row shows.
    @Published private(set) var active: LeoRowPane
    /// The start screen shows a pane its row left with unsaved edits:
    /// leaving it asks first (`leaveOrphanedStartScreen`).
    @Published private(set) var isStartScreenOrphan = false
    /// What a row is called in a prompt about its pane (wired by the session).
    var rowName: (LeoRowKey) -> String? = { _ in nil }
    /// An agent row's display name (wired by the runtime); nil falls back to
    /// the agent's name.
    var agentDisplayName: @MainActor (LeoRowKey) -> String? = { _ in nil }

    private var panes: [LeoRowKey: LeoRowPane] = [:]
    /// Rows in the order their panes were made, for a stable ask order.
    private var order: [LeoRowKey] = []
    /// Panes whose hidden rows went with unsaved edits.
    private var orphans: [LeoRowPane] = []
    let makeAccess: @MainActor (LeoHostID) throws -> any LeoFileAccess
    private let confirm: Confirm
    /// Which agent browsers exist, for the rows' panes to show; nil for none.
    private let presence: (any LeoAgentBrowserPresence)?
    private var stopObservingPresence: (() -> Void)?
    /// The plugin system the rows' plugin views read from; nil for none.
    var pluginHost: (any LeoPluginPaneHosting)? {
        didSet { all.forEach { $0.pluginHost = pluginHost } }
    }

    /// Builds a pane's change bars (wired by the session once it has git); applied to the
    /// panes made before and after.
    var makeChangeBars: (@MainActor (LeoRowPane) -> LeoChangeBarsModel)? {
        didSet { all.forEach { $0.tabs.store.changeBars = makeChangeBars?($0) } }
    }

    /// Saves the rows' documents that waited for their machine once it reconnects (wired by the
    /// session); every pane's store registers, those made before and after.
    var pendingSaves: LeoPendingSaveCoordinator? {
        didSet { all.forEach { pendingSaves?.register($0.tabs.store) } }
    }

    /// The unreachable machines, for each browser's "Cached N min ago"; applied to the panes made
    /// before and after.
    private(set) var hostOutages: [LeoHostID: LeoOfflineHost] = [:]

    func setHostOutages(_ outages: [LeoHostID: LeoOfflineHost]) {
        hostOutages = outages
        all.forEach { $0.browser.setHostOutages(outages) }
    }

    /// Builds an agent row's Changes model (wired by the session once it has git); applied to the
    /// panes made before and after. A model is made once per pane, never replaced.
    var makeChangesModel: (@MainActor (LeoRowKey, LeoRowPane) -> LeoChangesModel?)? {
        didSet {
            for (key, pane) in panes where pane.changes == nil { pane.changes = makeChangesModel?(key, pane) }
        }
    }

    /// Builds a row's project search (wired by the session once it has git); applied to the panes
    /// made before and after. Each pane makes its search when Search is first shown.
    var makeSearch: (@MainActor (LeoRowPane) -> LeoRowSearch?)? {
        didSet { panes.values.forEach { $0.makeSearch = makeSearch } }
    }

    /// Builds a row's file watcher (wired by the session once it has machines); applied to the panes
    /// made before and after. A watcher is made once per pane.
    var makeFileWatcher: (@MainActor (LeoRowKey, LeoRowPane) -> LeoOpenFileWatcher?)? {
        didSet {
            for (key, pane) in panes where pane.fileWatcher == nil { pane.fileWatcher = makeFileWatcher?(key, pane) }
        }
    }

    init(
        makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess, confirm: @escaping Confirm,
        presence: (any LeoAgentBrowserPresence)? = nil
    ) {
        self.makeAccess = makeAccess
        self.confirm = confirm
        self.presence = presence
        let startScreen = LeoRowPane(makeAccess: makeAccess)
        active = startScreen
        insert(startScreen, for: .startScreen)
        observePresence()
    }

    /// One pane standing in for a window's (a split built around a given
    /// editor and browser): it keeps its own prompt.
    init(startScreen pane: LeoRowPane, presence: (any LeoAgentBrowserPresence)? = nil) {
        makeAccess = LeoWindowSession.noFileAccess
        confirm = { _, _ in .cancel }
        self.presence = presence
        active = pane
        insert(pane, for: .startScreen, installingPrompt: false)
        observePresence()
    }

    /// Every pane, the one on screen first, then the rest as made, then
    /// those whose rows went.
    var all: [LeoRowPane] {
        let keyed = order.compactMap { panes[$0] }
        return [active] + (keyed + orphans).filter { $0 !== active }
    }

    /// Every tab of every pane, for the gate.
    var allEditors: [LeoEditorPaneModel] { all.flatMap(\.editors) }
    var hasUnsavedEdits: Bool { all.contains(where: \.hasUnsavedEdits) }
    var keys: [LeoRowKey] { order }

    func existingPane(for key: LeoRowKey) -> LeoRowPane? { panes[key] }

    /// `key`'s pane, made empty the first time it's asked for.
    func pane(for key: LeoRowKey) -> LeoRowPane {
        if let pane = panes[key] { return pane }
        let pane = LeoRowPane(makeAccess: makeAccess)
        insert(pane, for: key)
        return pane
    }

    /// The row's Open Browser: finds or makes `key`'s agent browser (on a
    /// blank page) and puts it in front in the row's pane. False for a row
    /// with no agent, or when this Mac can't run the browser.
    @discardableResult
    func openAgentBrowser(for key: LeoRowKey) -> Bool {
        guard let presence, let browserKey = key.agentBrowserKey, presence.openBrowser(for: browserKey) != nil else { return false }
        let pane = pane(for: key)
        syncAgentBrowser(of: pane, for: key)
        pane.showAgentBrowser()
        return true
    }

    /// The row's plugin view: `ref` in front in the row's pane, and the plugin
    /// told once that the person opened it. Choosing the view that is already
    /// open only brings it forward. False without a plugin system.
    @discardableResult
    func openPluginView(_ ref: LeoPluginViewRef, for key: LeoRowKey) -> Bool {
        guard let pluginHost else { return false }
        let pane = pane(for: key)
        if pane.pluginView != ref { pluginHost.open(ref) }
        pane.showPluginView(ref)
        return true
    }

    /// The window now shows `key`'s row: its pane goes on screen.
    func activate(_ key: LeoRowKey) {
        let pane = pane(for: key)
        if activeKey != key { activeKey = key }
        if active !== pane { active = pane }
        for other in all { other.setOnScreen(other === pane) }
    }

    /// Closes `key`'s pane, asking first about each tab with unsaved
    /// edits. `false` when the user cancelled (or Save failed): the pane
    /// stays, with the tabs not yet closed.
    func close(_ key: LeoRowKey) async -> Bool {
        guard let pane = panes[key] else { return true }
        guard await pane.closeAll() else { return false }
        // Its row went (or was carried on) meanwhile: nothing left to do.
        guard panes[key] === pane else { return true }
        remove(key)
        await pane.release()
        return true
    }

    /// `key`'s row went without asking (its shell exited, its agent left):
    /// a clean pane closes; one with unsaved edits is kept -- on the start
    /// screen when it was on screen, otherwise until the window closes.
    func rowRemoved(_ key: LeoRowKey) {
        guard let pane = panes[key] else { return }
        pane.closePluginView()  // its agent is gone; a kept pane must not show the view for it
        guard pane.hasUnsavedEdits else {
            remove(key)
            Task { await pane.release() }
            return
        }
        guard key != .startScreen else { return }
        if pane === active {
            rekey(key, to: .startScreen)
            isStartScreenOrphan = true
        } else {
            remove(key)
            orphans.append(pane)
        }
    }

    /// `old`'s row carries on as `new`'s (B-082): its pane goes along, and
    /// a pane `new` already had goes as a removed row's does.
    func rekey(_ old: LeoRowKey, to new: LeoRowKey) {
        guard old != new, let pane = panes[old] else { return }
        if panes[new] != nil { rowRemoved(new) }
        remove(old)
        insert(pane, for: new)
        if let ref = pane.pluginView, !new.isAgent(ref.agent) { pane.closePluginView() }
        if activeKey == old { activeKey = new }
        syncAgentBrowser(of: pane, for: new)
    }

    /// `host`'s list, fetched while connected, no longer has these agents
    /// or dispatches (`isListed` says which it has): their panes go as a
    /// removed row's do. The row on screen keeps its pane until it's left.
    func pruneAgents(on host: LeoHostID, keeping isListed: (_ name: String, _ dispatchID: String?) -> Bool) {
        let gone = order.filter { key in
            guard case .agent(let keyHost, let name, let dispatchID) = key, keyHost == host, key != activeKey else { return false }
            return !isListed(name, dispatchID)
        }
        gone.forEach(rowRemoved)
    }

    /// Before the start screen is replaced: a pane its row left there with
    /// unsaved edits is closed, asking first. `false` on Cancel.
    func leaveOrphanedStartScreen() async -> Bool {
        guard isStartScreenOrphan else { return true }
        return await close(.startScreen)
    }

    /// The window is gone: every pane drops its document without asking
    /// (its closes asked first) and lets go of its file access.
    func releaseAll() async {
        let all = all
        panes = [:]
        order = []
        orphans = []
        isStartScreenOrphan = false
        for pane in all { await pane.release() }
    }

    // MARK: - Helpers

    private func insert(_ pane: LeoRowPane, for key: LeoRowKey, installingPrompt: Bool = true) {
        panes[key] = pane
        order.append(key)
        pane.pluginHost = pluginHost
        pane.tabs.store.changeBars = makeChangeBars?(pane)
        pendingSaves?.register(pane.tabs.store)
        pane.browser.setHostOutages(hostOutages)
        pane.changes = makeChangesModel?(key, pane)
        pane.makeSearch = makeSearch
        if pane.fileWatcher == nil { pane.fileWatcher = makeFileWatcher?(key, pane) }
        pane.makeChangesContent = { [weak pane, makeAccess] model in
            guard let pane else { return LeoChangesPlaceholderViewController(model: model) }
            return LeoChangesDiffHostViewController(
                dependencies: .row(
                    model: model, documents: pane.tabs.store, makeAccess: makeAccess,
                    openInEditor: { [weak pane] path, line in pane?.openChangedFile(path, line: line) },
                    keepEdits: { [weak pane] document in await pane?.keepInBackgroundTab(document) ?? false }),
                fileList: LeoChangesFileListControl(
                    isShown: pane.changesFileListShown, toggle: { [weak pane] in Task { await pane?.toggleChangesFileList() } }))
        }
        pane.setOnScreen(key == activeKey)
        pane.agentName = { [weak self] in
            guard case .agent(_, let name, _) = key else { return nil }
            return self?.agentDisplayName(key) ?? name
        }
        pane.tabs.store.workspaceRoot = { [weak pane] in pane?.browser.root?.path }
        pane.requestCloseAgentBrowser = { [weak self, weak pane] in
            guard let self, let browserKey = self.key(holding: pane)?.agentBrowserKey else { return }
            presence?.closeBrowser(for: browserKey)
        }
        syncAgentBrowser(of: pane, for: key)
        guard installingPrompt else { return }
        pane.tabs.confirmUnsaved = { [weak self, weak pane] document in
            guard let self else { return .cancel }
            let isOnScreen = pane === active
            return await confirm(document, isOnScreen ? nil : rowName(self.key(holding: pane) ?? .startScreen))
        }
    }

    private func observePresence() {
        stopObservingPresence = presence?.observe { [weak self] change in
            guard let self else { return }
            let key: LeoAgentBrowserKey = switch change {
            case .opened(let key), .closed(let key): key
            }
            for (rowKey, pane) in panes where rowKey.agentBrowserKey == key { syncAgentBrowser(of: pane, for: rowKey) }
        }
    }

    /// `pane` shows its agent's browser while the presence has one.
    private func syncAgentBrowser(of pane: LeoRowPane, for key: LeoRowKey) {
        guard let presence, let browserKey = key.agentBrowserKey else { return }
        if let source = presence.browser(for: browserKey) {
            pane.attachAgentBrowser(source)
        } else {
            pane.detachAgentBrowser()
        }
    }

    private func remove(_ key: LeoRowKey) {
        panes[key] = nil
        order.removeAll { $0 == key }
        if key == .startScreen { isStartScreenOrphan = false }
    }

    private func key(holding pane: LeoRowPane?) -> LeoRowKey? {
        guard let pane else { return nil }
        return panes.first { $0.value === pane }?.key
    }
}
