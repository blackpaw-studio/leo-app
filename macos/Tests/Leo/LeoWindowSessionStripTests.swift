import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The window's side of the chat's live terminal strip: which agents' strips
/// the user hid, and whether the agent's terminal-and-chat column is on screen.
@MainActor
struct LeoWindowSessionStripTests {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")
    private static let beta = LeoAgentID(host: .local, name: "beta")
    private static let agent = LeoAgentPaneAgent(
        ref: LeoPluginAgentRef(machine: "localhost", name: "alpha"),
        identity: LeoAgentIdentity(host: .local, name: "alpha", workspace: "/w/alpha"))

    private func session() -> LeoWindowSession { LeoWindowSession(defaults: LeoInMemoryDefaults()) }

    // MARK: Hiding

    @Test func hidingAStripIsPerAgent() {
        let session = session()
        session.setStripHidden(true, for: Self.alpha)
        #expect(session.hiddenStripAgents == [Self.alpha])
        session.setStripHidden(false, for: Self.alpha)
        #expect(session.hiddenStripAgents.isEmpty)
    }

    @Test func switchingToTheTerminalBringsTheAgentsStripBack() {
        let session = session()
        session.setStripHidden(true, for: Self.alpha)
        session.setStripHidden(true, for: Self.beta)
        session.choose(.terminal, for: Self.alpha)
        #expect(session.hiddenStripAgents == [Self.beta])
    }

    @Test func choosingChatKeepsTheStripHidden() {
        let session = session()
        session.setStripHidden(true, for: Self.alpha)
        session.choose(.chat, for: Self.alpha)
        #expect(session.hiddenStripAgents == [Self.alpha])
    }

    // MARK: The agent column

    private func idePane(_ session: LeoWindowSession) throws -> LeoAgentPaneModel {
        let pane = try #require(session.agentPane)
        pane.setAgent(Self.agent)
        pane.setPlacement(.dock)
        return pane
    }

    @Test func theClassicColumnIsAlwaysOnScreen() {
        #expect(session().isAgentColumnOnScreen)
    }

    @Test func theDockColumnIsOnScreenOnlyOnTheAgentTab() throws {
        let session = session()
        let pane = try idePane(session)
        #expect(session.isAgentColumnOnScreen)
        pane.tapTab(LeoAgentPaneTab.terminalID)
        #expect(!session.isAgentColumnOnScreen)
        pane.tapTab(LeoAgentPaneTab.agentID)
        #expect(session.isAgentColumnOnScreen)
    }

    @Test func leavingTheIDELayoutPutsTheColumnBack() throws {
        let session = session()
        let pane = try idePane(session)
        pane.tapTab(LeoAgentPaneTab.terminalID)
        pane.setPlacement(.classic)
        #expect(session.isAgentColumnOnScreen)
    }

    @Test func theColumnStaysTrackedWhenThePaneIsRebuilt() throws {
        let session = session()
        _ = try idePane(session)
        session.builtInPanes = LeoBuiltInPaneSettings(defaults: LeoInMemoryDefaults())
        let rebuilt = try idePane(session)
        #expect(session.isAgentColumnOnScreen)
        rebuilt.tapTab(LeoAgentPaneTab.terminalID)
        #expect(!session.isAgentColumnOnScreen)
        session.builtInPanes = LeoBuiltInPaneSettings(defaults: LeoInMemoryDefaults())
        // A rebuilt pane is classic with no agent until the detail column feeds it.
        #expect(session.isAgentColumnOnScreen)
    }
}
