import AppKit
import Combine

/// The tool toggles' actions and state: Files, the agent's Browser and the
/// Agent Pane, from the toolbar and from View ▸ Show/Hide Files, Show/Hide
/// Agent Browser and Show/Hide Agent Pane. Every toolbar toggle is also a
/// menu item (HIG), and both read the same `LeoToolbarToolState`.
extension TerminalController {
    /// The shown agent's panels, folded for the toggles and the menu titles.
    /// "Shown" is the row whose pane is on screen: an agent row, not a
    /// terminal row or the start screen.
    var leoToolState: LeoToolbarToolState {
        guard let leoSession, let leoRuntime else { return .none }
        let panes = leoSession.panes
        let pane = panes.active
        var hasAgent = false
        if case .agent = panes.activeKey { hasAgent = true }
        return LeoToolbarToolState(
            hasAgent: hasAgent, browserSettingOn: leoRuntime.agentBrowsers.setting.isEnabled, filesOpen: pane.browser.isOpen,
            browserFront: pane.content == .agentBrowser, editorHasTabs: pane.hasOpenEditors,
            paneShown: leoSession.agentPane?.isShown ?? false, paneExpanded: leoSession.agentPane?.isExpanded ?? false,
            layout: leoSession.ideLayout.layout, changes: hasAgent ? changesInfo(of: pane) : nil)
    }

    /// The Changes button's data: absent until the row's folder is known to be a repository.
    private func changesInfo(of pane: LeoRowPane) -> LeoToolbarToolState.ChangesInfo? {
        pane.changes.flatMap { LeoToolbarToolState.ChangesInfo.make(for: $0, isFront: pane.content == .changes) }
    }

    /// The toggles' state, re-read (next turn) whenever any panel it folds
    /// can have changed: the selection, the window's panes and the one on
    /// screen (its tabs, browser and agent browser), the agent pane, or the
    /// Agent browser setting.
    var leoToolStates: AnyPublisher<LeoToolbarToolState, Never> {
        guard let leoRuntime, let leoSession else { return Empty().eraseToAnyPublisher() }
        func void<P: Publisher>(_ publisher: P) -> AnyPublisher<Void, Never> where P.Failure == Never {
            publisher.map { _ in () }.eraseToAnyPublisher()
        }
        let activePane = leoSession.panes.$active
            .map { pane in
                Publishers.MergeMany(
                    void(pane.objectWillChange), void(pane.browser.objectWillChange), void(pane.tabs.objectWillChange),
                    pane.changes.map { void($0.objectWillChange) } ?? Empty().eraseToAnyPublisher())
            }
            .switchToLatest()
        let agentPane = leoSession.$agentPane
            .map { $0.map { void($0.objectWillChange) } ?? Empty().eraseToAnyPublisher() }
            .switchToLatest()
        return Publishers.MergeMany(
            leoSelectionChanges, void(leoSession.panes.objectWillChange), void(activePane), void(agentPane),
            void(leoRuntime.agentBrowsers.setting.objectWillChange), void(leoSession.ideLayout.changes)
        )
        .receive(on: DispatchQueue.main)
        .prepend(())
        .map { [weak self] in self?.leoToolState ?? .none }
        .eraseToAnyPublisher()
    }

    /// The Files toolbar toggle: open or closed, nothing else. ⌥⌘B
    /// (`browseLeoAgentFiles`) keeps its extra focus step.
    @IBAction func toggleLeoFilesPanel(_ sender: Any?) {
        guard let runtime = leoRuntime else { return }
        let agent = runtime.editorContext(in: self)
        guard agent.name != nil, leoToolState.files.isEnabled else { return NSSound.beep() }
        switch leoToolState.filesStep {
        case .open: browseLeoFiles(for: agent)
        case .close: closeLeoBrowser()
        }
    }

    /// The Layout toolbar toggle: flips the IDE layout between 1a (dock) and
    /// 1b (split). Step 13b re-parents the agent surface on the change; the
    /// store's `changes` publisher is the seam it hooks.
    @IBAction func toggleLeoIDELayout(_ sender: Any?) {
        guard let session = leoSession, leoToolState.ideLayout.isEnabled else { return NSSound.beep() }
        session.ideLayout.toggle()
    }

    /// The Changes toolbar button and View ▸ Show/Hide Changes: opens the pinned tab (making it the
    /// first time), and with it in front shows the editor again.
    @IBAction func toggleLeoChangesTab(_ sender: Any?) {
        guard let pane = leoSession?.panes.active, leoToolState.changes.isEnabled else { return NSSound.beep() }
        if pane.content == .changes {
            pane.showEditor()
        } else {
            pane.showChanges()
        }
    }

    // MARK: Changes navigation

    /// What the Changes menu items read, from the window's front pane; nil while it shows no Changes diff.
    private var leoChangesMenuState: LeoChangesMenuState? {
        guard let pane = leoSession?.panes.active, pane.content == .changes, let model = pane.changes,
            let host = pane.changesDiffHost
        else { return nil }
        return LeoChangesMenuState(isDiffShown: host.shownPath != nil, navigation: model.fileNavigation, hunkCount: host.diff.hunks.count)
    }

    /// Runs `command` on the front pane's Changes diff when its item is enabled, else beeps.
    private func performLeoChangesCommand(_ command: LeoChangesMenuCommands.Command) {
        guard LeoChangesMenuCommands.isEnabled(command, in: leoChangesMenuState),
            let pane = leoSession?.panes.active, let model = pane.changes, let host = pane.changesDiffHost
        else { return NSSound.beep() }
        switch command {
        case .previousFile: model.selectPreviousFile()
        case .nextFile: model.selectNextFile()
        case .previousChange: host.diff.showPreviousHunk()
        case .nextChange: host.diff.showNextHunk()
        }
    }

    /// View ▸ Previous File and Next File (⌃⌥⌘[ and ⌃⌥⌘]): the changed files in the navigator's order.
    @IBAction func showPreviousLeoChangedFile(_ sender: Any?) { performLeoChangesCommand(.previousFile) }
    @IBAction func showNextLeoChangedFile(_ sender: Any?) { performLeoChangesCommand(.nextFile) }

    /// View ▸ Previous Change and Next Change (⇧⌥⌘[ and ⇧⌥⌘]): the hunks of the shown file.
    @IBAction func showPreviousLeoChange(_ sender: Any?) { performLeoChangesCommand(.previousChange) }
    @IBAction func showNextLeoChange(_ sender: Any?) { performLeoChangesCommand(.nextChange) }

    /// View ▸ Show/Hide Agent Browser and the Browser toggle. Hiding keeps
    /// the browser open behind the editor when files are open; otherwise it
    /// closes, as the browser's own Close does.
    @IBAction func toggleLeoAgentBrowser(_ sender: Any?) {
        guard let panes = leoSession?.panes, leoToolState.browser.isEnabled else { return NSSound.beep() }
        switch leoToolState.browserStep {
        case .open: if !panes.openAgentBrowser(for: panes.activeKey) { NSSound.beep() }
        case .showEditor: panes.active.showEditor()
        case .close: panes.active.closeAgentBrowser()
        }
    }

    /// Returns nil for items that aren't the tool toggles'.
    func validateLeoToolMenuItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(toggleLeoAgentBrowser(_:)):
            let state = leoToolState
            item.title = state.browserMenuTitle
            item.isHidden = !state.browser.isPresent
            return state.browser.isEnabled
        case #selector(toggleLeoChangesTab(_:)):
            let state = leoToolState
            item.title = state.changesMenuTitle
            item.isHidden = !state.changes.isPresent
            return state.changes.isEnabled
        case #selector(showPreviousLeoChangedFile(_:)):
            return LeoChangesMenuCommands.isEnabled(.previousFile, in: leoChangesMenuState)
        case #selector(showNextLeoChangedFile(_:)):
            return LeoChangesMenuCommands.isEnabled(.nextFile, in: leoChangesMenuState)
        case #selector(showPreviousLeoChange(_:)):
            return LeoChangesMenuCommands.isEnabled(.previousChange, in: leoChangesMenuState)
        case #selector(showNextLeoChange(_:)):
            return LeoChangesMenuCommands.isEnabled(.nextChange, in: leoChangesMenuState)
        case #selector(toggleLeoIDELayout(_:)):
            let state = leoToolState
            item.title = state.ideLayoutMenuTitle
            item.isHidden = !state.ideLayout.isPresent
            return state.ideLayout.isEnabled
        default:
            return nil
        }
    }
}
