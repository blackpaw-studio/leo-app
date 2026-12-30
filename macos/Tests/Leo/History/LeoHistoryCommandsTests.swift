import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Back and Forward themselves: they show the target as a click would, and
/// never record the show they cause.
@MainActor struct LeoHistoryCommandsTests {
    @Test func aBackThatFinishesLateMovesThePositionAndRecordsNothing() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        await app.click("b", in: window)
        app.host.heldConfirmations = 1

        #expect(app.go(.back, in: window))
        await app.settle { app.host.pendingConfirmationCount == 1 }
        #expect(window.back == app.agent("a"), "nothing moves until the show lands")
        #expect(window.forward == nil)
        app.host.resumeConfirmation(true)
        await app.settle { window.forward != nil }

        #expect(window.back == nil)
        #expect(window.forward == app.agent("b"))
    }

    @Test func aCancelledBackLeavesThePositionAlone() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        await app.click("b", in: window)
        app.host.heldConfirmations = 1

        app.go(.back, in: window)
        await app.settle { app.host.pendingConfirmationCount == 1 }
        app.host.resumeConfirmation(false)
        await app.drain()

        #expect(window.back == app.agent("a"))
        #expect(window.forward == nil)
    }

    @Test func nothingToGoToDoesNothing() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        #expect(!app.go(.back, in: window))
        #expect(!app.go(.forward, in: window))
    }

    @Test func goingBackOpensTheCollapsedSection() async throws {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        await app.click("b", in: window)
        let row = try #require(app.model.rows.first { $0.name == "a" })
        app.model.toggleCollapsed(LeoSidebarLayout.sectionID(of: row, preferences: app.model.preferences), host: .local)
        #expect(!app.model.visibleRows.contains { $0.id == row.id })

        app.go(.back, in: window)

        #expect(app.model.visibleRows.contains { $0.id == row.id })
    }

    @Test func goingBackToAStoppedAgentShowsItsChat() async throws {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        let stopped = try #require(app.model.rows.first { $0.name == "s" })
        app.registry.showChat(of: stopped, in: window.id, model: app.model)
        await app.click("a", in: window)
        window.select(.terminal, for: stopped.id)

        app.go(.back, in: window)

        #expect(window.currentChatLayout.showsChat)
        #expect(app.model.selection == stopped.id)
        #expect(window.forward == app.agent("a"))
    }

    @Test func goingBackToAnAgentShownInAnotherWindowFocusesItAndChangesNeitherHistory() async {
        let app = LeoHistoryFixture()
        let first = app.openWindow()
        let second = app.openWindow()
        await app.click("b", in: first)
        await app.click("c", in: first)
        await app.click("b", in: second)
        await app.settle { app.model.attachCount(for: LeoAgentRow.ID(host: .local, name: "b")) > 0 }
        let focuses = app.host.focused.count

        app.go(.back, in: first)

        #expect(app.host.focused.count == focuses + 1)
        #expect(app.host.focused.last?.windowID == second.id)
        #expect(first.back == app.agent("b"))
        #expect(first.forward == nil)
        #expect(second.back == nil)
        #expect(second.forward == nil)
    }

    @Test func goingBackToTheInboxShowsIt() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        window.terminals.selectInbox()
        await app.click("a", in: window)
        #expect(window.back == .inbox)

        app.go(.back, in: window)

        #expect(window.terminals.isInboxSelected)
        #expect(window.forward == app.agent("a"))
    }

    @Test func goingBackToATerminalShowsItsShell() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        let shell = await app.newTerminal(in: window)
        await app.click("a", in: window)

        app.go(.back, in: window)
        await app.settle { window.forward != nil }

        #expect(app.host.isShown(shell))
        #expect(window.forward == app.agent("a"))
    }

    @Test func steppingQuicklyWithControlTabKeepsOnlyTheRowStoppedOn() {
        let app = LeoHistoryFixture(names: ["a", "b", "c"])
        let window = LeoWindowID()
        let now = ContinuousClock.now
        let history = LeoWindowHistory(window: window) { now }
        history.title = { _ in "title" }
        let terminals = LeoWindowTerminals()
        app.model.attachRequested = { row, _, _ in history.didShow(.agent(row.id), cause: LeoShowCause.current) }
        app.model.selectAgentRow(LeoAgentRow.ID(host: .local, name: "a"))
        history.didShow(app.agent("a"), cause: .automatic)

        LeoRowCommands.perform(.next, model: app.model, terminals: terminals, from: window)
        LeoRowCommands.perform(.next, model: app.model, terminals: terminals, from: window)

        #expect(history.buttons.back?.item == app.agent("a"))
    }
}
