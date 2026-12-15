import Combine
import Foundation
import LeoKit

/// The agent pane's live model, one per window: the remembered state
/// (expanded, selected tab, height; shared app-wide through the store), the
/// tabs (the built-in Terminal, when on, then what the plugins contribute),
/// and the agent the window shows. It opens the pane slots plugins render
/// into; the views mount what `mounts` names, and those hosts report
/// visibility through the plugin surfaces. Without a plugin system it still
/// works: the Terminal is the only tab.
@MainActor final class LeoAgentPaneModel: ObservableObject {
    @Published private(set) var state: LeoAgentPaneState
    @Published private(set) var tabs: [LeoAgentPaneTab] = []
    /// The agent the window shows; nil for a terminal or nothing selected.
    @Published private(set) var agent: LeoAgentPaneAgent?
    /// Where the row sits: the IDE placements add the Agent tab. Set by the
    /// detail column, which owns the layout (step 13b).
    @Published private(set) var placement: LeoIDEPlacement = .classic
    /// The drawer as it was before an IDE placement took it, given back on leaving.
    private var classicState: LeoAgentPaneState?
    /// The Agent tab's summary: the agent's activity line as it changes.
    /// Nil leaves the tab without one.
    var agentActivity: ((LeoAgentIdentity) -> AnyPublisher<String?, Never>)?

    let surfaces: LeoPluginSurfaces?
    /// What the Terminal tab runs on; set by the window's session once it has a
    /// controller. Without it the Terminal tab draws nothing.
    var drawer: LeoDrawerEnvironment? {
        didSet { drawer?.mainFocusOverride = { [weak self] in self?.focusEditorIfIDE() ?? false } }
    }
    /// Takes the keyboard into the editor (step 13b); set by the detail column
    /// that hosts it.
    var focusEditor: (@MainActor () -> Void)?
    private let store: LeoAgentPaneStateStore
    private let settings: LeoBuiltInPaneSettings
    private var subscription: AnyCancellable?
    private var settingsSubscription: AnyCancellable?

    init(surfaces: LeoPluginSurfaces?, settings: LeoBuiltInPaneSettings, store: LeoAgentPaneStateStore) {
        self.surfaces = surfaces
        self.settings = settings
        self.store = store
        state = store.load()
        // `changes` fires before a change lands; the hop reads the new plugins.
        subscription = surfaces?.changes
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.refreshTabs() } }
        // The published value is the new one (reading the property here would still see the old).
        settingsSubscription = settings.$showsTerminalTab.dropFirst()
            .sink { [weak self] in self?.refreshTabs(showsTerminal: $0) }
        refreshTabs()
    }

    /// Nothing is drawn without an agent and at least one tab.
    var isShown: Bool { Self.isShown(agent: agent, tabs: tabs) }

    nonisolated static func isShown(agent: LeoAgentPaneAgent?, tabs: [LeoAgentPaneTab]) -> Bool { agent != nil && !tabs.isEmpty }
    var isExpanded: Bool { isShown && state.isExpanded }
    var selectedTabID: String? { state.resolvedSelection(available: tabs.map(\.id)) }
    var mounts: LeoAgentPaneMounts { LeoAgentPaneMounts(tabs: tabs, state: state, agent: agent) }

    func setAgent(_ next: LeoAgentPaneAgent?) {
        guard next != agent else { return }
        agent = next
        openSlots()
    }

    /// Entering an IDE placement opens the Agent tab (the agent's own
    /// terminal now lives there); 1b's drawer is always open. Leaving gives
    /// the drawer back as it was. Neither is remembered as the user's choice.
    func setPlacement(_ next: LeoIDEPlacement) {
        guard next != placement else { return }
        let previous = placement
        placement = next
        refreshTabs()
        if !previous.isIDE {
            classicState = state
            apply(LeoAgentPaneState(isExpanded: true, selectedTabID: LeoAgentPaneTab.agentID, height: state.height), persisting: false)
        } else if !next.isIDE {
            let classic = classicState ?? state
            classicState = nil
            apply(LeoAgentPaneState(isExpanded: classic.isExpanded, selectedTabID: classic.selectedTabID, height: state.height))
        } else if next == .split, !state.isExpanded {
            apply(LeoAgentPaneState(isExpanded: true, selectedTabID: state.selectedTabID, height: state.height), persisting: false)
        }
    }

    /// 1b's drawer is the agent's full-height column: a tab tap only selects.
    func tapTab(_ id: String) {
        let next = state.tappingTab(id, available: tabs.map(\.id))
        guard placement != .split || next.isExpanded else { return }
        apply(next)
    }

    func toggle() {
        guard placement != .split else { return }
        apply(state.toggled(available: tabs.map(\.id)))
    }

    /// The keyboard goes back to the main view: the editor while an IDE
    /// layout has the agent in the drawer, else the agent's own surface.
    func focusMain() {
        if !focusEditorIfIDE() { drawer?.focusMain() }
    }

    func setHeight(_ proposed: CGFloat, columnHeight: CGFloat) {
        apply(state.settingHeight(proposed, columnHeight: columnHeight))
    }

    // MARK: Private

    private func focusEditorIfIDE() -> Bool {
        guard placement.isIDE, let focusEditor else { return false }
        focusEditor()
        return true
    }

    private func apply(_ next: LeoAgentPaneState, persisting: Bool = true) {
        guard next != state else { return }
        state = next
        if persisting { remember(next) }
        openSlots()
    }

    /// What is saved for every window. An IDE placement's drawer (the Agent
    /// tab, open) is not the user's choice for the classic one, so there only
    /// the height is: folded into the classic state, which is what comes back.
    private func remember(_ next: LeoAgentPaneState) {
        guard placement.isIDE, let classic = classicState else { return store.save(next) }
        let folded = LeoAgentPaneState(isExpanded: classic.isExpanded, selectedTabID: classic.selectedTabID, height: next.height)
        classicState = folded
        store.save(folded)
    }

    private func refreshTabs(showsTerminal: Bool? = nil) {
        let next = LeoAgentPaneTabs.make(
            from: surfaces?.manager?.plugins ?? [], showsTerminal: showsTerminal ?? settings.showsTerminalTab,
            placement: placement)
        guard next != tabs else { return }
        tabs = next
        openSlots()
    }

    /// Asks each plugin for the slots the pane is about to show, once each:
    /// a slot the plugin already holds is skipped.
    private func openSlots() {
        guard let manager = surfaces?.manager else { return }
        let mounts = mounts
        for key in mounts.pluginKeys {
            guard !manager.slots.slots(of: key.pluginID).contains(key.slot) else { continue }
            manager.open(key.slot, plugin: key.pluginID)
        }
    }
}
