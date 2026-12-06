import Testing

@testable import Ghostty
@testable import LeoKit

/// The pane model without a plugin system: the built-in Terminal is the only tab.
@MainActor
struct LeoAgentPaneModelTests {
    private let agent = LeoAgentPaneAgent(
        ref: LeoPluginAgentRef(machine: "localhost", name: "alfred"),
        identity: LeoAgentIdentity(host: .local, name: "alfred", workspace: "/w/alfred"))

    private func model(defaults: LeoInMemoryDefaults = LeoInMemoryDefaults()) -> (LeoAgentPaneModel, LeoBuiltInPaneSettings) {
        let settings = LeoBuiltInPaneSettings(defaults: defaults)
        return (LeoAgentPaneModel(surfaces: nil, settings: settings, store: LeoAgentPaneStateStore(defaults: defaults)), settings)
    }

    @Test func withNoPluginSystemAnAgentShowsAOneTabTerminalPane() {
        let (model, _) = model()
        model.setAgent(agent)
        #expect(model.isShown)
        #expect(model.tabs.map(\.id) == ["leo.terminal"])
        #expect(model.selectedTabID == "leo.terminal")
    }

    @Test func withNoAgentThereIsNoPane() {
        #expect(!model().0.isShown)
    }

    @Test func turningTheTerminalTabOffWithNoPluginsHidesThePane() {
        let (model, settings) = model()
        model.setAgent(agent)
        settings.setShowsTerminalTab(false)
        #expect(model.tabs.isEmpty)
        #expect(!model.isShown)
        settings.setShowsTerminalTab(true)
        #expect(model.isShown)
    }

    @Test func aSwitchStoredOffStartsWithoutTheTerminalTab() {
        let defaults = LeoInMemoryDefaults()
        LeoBuiltInPaneSettings(defaults: defaults).setShowsTerminalTab(false)
        let (model, _) = model(defaults: defaults)
        model.setAgent(agent)
        #expect(!model.isShown)
    }

    @Test func expandingMountsTheTerminalBodyByIdentity() {
        let (model, _) = model()
        model.setAgent(agent)
        model.toggle()
        #expect(model.mounts.body == .terminal(agent.identity))
        #expect(model.mounts.summaries == [.terminal(agent.identity)])
    }

    // MARK: The IDE placements (step 13b)

    @Test(arguments: [LeoIDEPlacement.dock, .split])
    func enteringAnIDEPlacementOpensTheAgentTab(_ placement: LeoIDEPlacement) {
        let (model, _) = model()
        model.setAgent(agent)
        model.setPlacement(placement)
        #expect(model.isExpanded)
        #expect(model.selectedTabID == LeoAgentPaneTab.agentID)
        #expect(model.mounts.body == .agent(agent.identity))
    }

    @Test func leavingTheIDEGivesTheDrawerBackAsItWas() throws {
        let defaults = LeoInMemoryDefaults()
        let (model, _) = model(defaults: defaults)
        model.setAgent(agent)
        let classic = model.state
        model.setPlacement(.dock)
        try #require(model.state != classic)
        model.setPlacement(.split)
        model.setPlacement(.classic)
        #expect(model.state == classic)
        #expect(!model.isExpanded)
        #expect(LeoAgentPaneStateStore(defaults: defaults).load() == classic, "the IDE's own selection isn't remembered")
    }

    @Test func theSplitDrawerNeverCollapsesToItsTabStrip() {
        let (model, _) = model()
        model.setAgent(agent)
        model.setPlacement(.split)
        model.tapTab(LeoAgentPaneTab.agentID)
        model.toggle()
        #expect(model.isExpanded)
        model.tapTab(LeoAgentPaneTab.terminalID)
        #expect(model.isExpanded)
        #expect(model.selectedTabID == LeoAgentPaneTab.terminalID)
    }

    @Test func entering1BFromACollapsedDockOpensTheDrawer() {
        let (model, _) = model()
        model.setAgent(agent)
        model.setPlacement(.dock)
        model.toggle()
        #expect(!model.isExpanded)
        model.setPlacement(.split)
        #expect(model.isExpanded)
    }

    @Test(arguments: [LeoIDEPlacement.dock, .split])
    func interactingInTheIDERemembersOnlyTheHeight(_ placement: LeoIDEPlacement) throws {
        let defaults = LeoInMemoryDefaults()
        let (model, _) = model(defaults: defaults)
        model.setAgent(agent)
        let classic = model.state
        model.setPlacement(placement)
        model.tapTab(LeoAgentPaneTab.terminalID)
        model.toggle()
        model.tapTab(LeoAgentPaneTab.agentID)
        model.setHeight(300, columnHeight: 1_000)
        let height = model.state.height
        try #require(height != classic.height)

        let expected = LeoAgentPaneState(isExpanded: classic.isExpanded, selectedTabID: classic.selectedTabID, height: height)
        // What another window (or the next launch) loads.
        #expect(LeoAgentPaneStateStore(defaults: defaults).load() == expected)
        model.setPlacement(.classic)
        #expect(model.state == expected, "leaving the IDE gives the classic drawer back, at the height set there")
    }

    /// "Back to the main view" is the editor while an IDE layout has the agent in the drawer.
    @Test func focusMainGoesToTheEditorInAnIDEPlacementAndToTheAgentOtherwise() {
        let (model, _) = model()
        var focused: [String] = []
        model.drawer = LeoDrawerEnvironment(
            shells: LeoDrawerShells(app: { nil }), launch: { _ in .unavailable("test") }, focusMain: { focused.append("agent") })
        model.focusEditor = { focused.append("editor") }
        model.setAgent(agent)

        model.focusMain()
        model.drawer?.focusMain()
        model.setPlacement(.dock)
        model.focusMain()
        model.drawer?.focusMain()
        model.setPlacement(.classic)
        model.focusMain()

        #expect(focused == ["agent", "agent", "editor", "editor", "agent"])
    }
}
