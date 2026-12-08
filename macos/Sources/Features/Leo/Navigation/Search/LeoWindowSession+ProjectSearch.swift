import AppKit
import Combine
import LeoKit

/// A row's project search (spec 04): the model, the opener its results go through, and the
/// workspace both are for. Search and Replace are off while that workspace's machine is.
@MainActor final class LeoRowSearch {
    let scope: LeoQuickOpenScope
    let model: LeoProjectSearchModel
    let opener: LeoSearchResultOpener
    let replace: LeoReplaceAllCoordinator
    private var outageSubscription: AnyCancellable?

    init(
        scope: LeoQuickOpenScope, model: LeoProjectSearchModel, opener: LeoSearchResultOpener, replace: LeoReplaceAllCoordinator,
        outages: some Publisher<[LeoHostID: LeoOfflineHost], Never>
    ) {
        self.scope = scope
        self.model = model
        self.opener = opener
        self.replace = replace
        opener.onReplaceInFile = { [weak replace] tab in
            replace?.run { replace in
                guard case .refused(let reason) = await replace.replaceInFile(tab) else { return }
                NSSound.beep()
                replace.show([reason])
            }
        }
        outageSubscription = outages
            .map { $0[scope.host].map { "\($0.machine) is offline" } }
            .removeDuplicates()
            .sink { [weak model] reason in model?.offlineReason = reason }
    }

    /// The key `LeoRipgrepAvailability` keeps `host` under: one per machine, never shared by
    /// This Mac and a remote that happens to be called "local".
    static func ripgrepKey(for host: LeoHostID) -> String {
        switch host {
        case .local: "local"
        case .remote(let name): "remote:\(name)"
        }
    }

    /// The row's workspace changed or the row went: stop searching and take the preview away.
    func close() {
        replace.cancel()
        model.cancel()
        opener.endPreview()
    }
}

extension LeoWindowSession {
    /// ⇧⌘F: the navigator's Search mode on the row's workspace, its query focused. False when the
    /// row has no workspace to search.
    @discardableResult
    func showProjectSearch() -> Bool {
        let pane = panes.active
        guard pane.projectSearch() != nil else { return false }
        pane.setNavigatorMode(.search)
        browserPane?.sync()
        browserPane?.focusList()
        return true
    }

    /// ⌘G/⇧⌘G from the editor: steps the Search navigator's results while it is the navigator in
    /// use and the editor's find bar is closed (plan decision 10).
    func stepSearchResults(forward: Bool, findBarShown: Bool) -> Bool {
        guard let navigator = browserPane?.searchNavigator else { return false }
        let pane = panes.active
        let isLast = pane.navigatorMode == .search && pane.browser.isOpen && browserPane?.isShowingSearch == true
        guard LeoSearchResultStepping.steps(
            focus: .editor(findBarShown: findBarShown), searchIsLastNavigator: isLast, hasResults: !navigator.search.files.isEmpty)
        else { return false }
        return navigator.stepResult(forward: forward)
    }

    /// A search for `pane`'s workspace, or nil while it has none or its machine has no runner.
    func makeRowSearch(for pane: LeoRowPane) -> LeoRowSearch? {
        guard let root = pane.browser.root, let path = root.path, let git = gitWorkspace?(root.host, path) else { return nil }
        let scope = LeoQuickOpenScope(host: root.host, path: path)
        let model = LeoProjectSearchModel(
            workspace: git, hostID: LeoRowSearch.ripgrepKey(for: root.host),
            machineName: root.host == .local ? "This Mac" : root.host.displayName,
            ripgrep: ripgrepAvailability, sleep: { try await Task.sleep(for: $0) })
        let opener = LeoSearchResultOpener(search: model, host: root.host, root: path, tabs: { [weak pane] in pane?.focused })
        opener.onError = { [weak self] error in LeoEditorAlerts.presentError(error, on: self?.window) }
        let replace = LeoReplaceAllCoordinator(
            search: model, host: root.host, root: path, store: { [weak pane] in pane?.tabs.store }, makeAccess: panes.makeAccess)
        return LeoRowSearch(scope: scope, model: model, opener: opener, replace: replace, outages: pane.browser.$hostOutages)
    }
}

extension TerminalController: LeoSearchResultStepper {
    /// Agents ▸ Search in Workspace… (⇧⌘F): roots the browser at the focused agent's workspace
    /// when it shows none, then shows its Search mode.
    @IBAction func showLeoProjectSearch(_ sender: Any?) {
        guard let leoSession, let runtime = leoRuntime else { return }
        let agent = runtime.editorContext(in: self)
        Task {
            if !leoSession.browser.isOpen {
                guard agent.name != nil else { return NSSound.beep() }
                await leoSession.browser.open(agent)
            }
            if !leoSession.showProjectSearch() { NSSound.beep() }
        }
    }

    func stepSearchResults(forward: Bool, findBarShown: Bool) -> Bool {
        leoSession?.stepSearchResults(forward: forward, findBarShown: findBarShown) ?? false
    }
}
