import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Which shows add a step: the real registry, model and coordinator over a
/// fake content host.
@MainActor struct LeoHistoryRecordingTests {
    @Test func aClickRecords() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        await app.click("b", in: window)
        #expect(window.history.buttons.back == LeoHistoryDestination(item: app.agent("a"), title: "a"))
    }

    @Test func arrowingAddsNothing() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        await app.click("b", in: window)
        LeoSidebarSelection.applyListWrite(app.agent("c"), model: app.model, terminals: window.terminals)
        LeoSidebarSelection.applyListWrite(app.agent("d"), model: app.model, terminals: window.terminals)
        window.history.refresh()
        #expect(window.back == app.agent("a"))
        #expect(window.forward == nil)
    }

    @Test func aFailedAttachRecordsNothing() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        app.host.openError = LeoDaemonError.transport("nope")
        await app.click("b", in: window)
        app.host.openError = nil
        await app.click("c", in: window)
        #expect(window.back == app.agent("a"))
    }

    @Test func aFocusReportAddsNothing() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        let first = app.host.handles[0]
        await app.click("b", in: window)
        await app.host.emitAndWait(.focusChanged(first))
        window.history.refresh()
        #expect(window.back == app.agent("a"))
        #expect(window.forward == nil)
    }

    @Test func closingTheShownTerminalAddsNothing() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        let neighbour = await app.newTerminal(in: window)
        await app.click("a", in: window)
        let closed = await app.newTerminal(in: window)
        app.host.neighbourOnClose = neighbour
        app.coordinator.closeTerminal(closed)
        window.terminals.remove(closed.surfaceID)
        #expect(window.back == app.agent("a"))
        app.goBack(window)
        #expect(window.forward == nil, "the shell that took over was never added")
    }

    @Test func aStartScreenShellRecords() async {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        await app.newTerminal(in: window, disposition: .placeholder(surfaceID: nil))
        #expect(window.back == app.agent("a"))
    }

    @Test func theInboxAndAStoppedAgentsChatAreSteps() async throws {
        let app = LeoHistoryFixture()
        let window = app.openWindow()
        await app.click("a", in: window)
        window.terminals.selectInbox()
        let stopped = try #require(app.model.rows.first { $0.name == "s" })
        app.registry.showChat(of: stopped, in: window.id, model: app.model)
        #expect(window.back == .inbox)
        app.goBack(window)
        #expect(window.back == app.agent("a"))
    }

    @Test func twoWindowsKeepSeparateHistories() async {
        let app = LeoHistoryFixture()
        let first = app.openWindow()
        let second = app.openWindow()
        await app.click("a", in: first)
        await app.click("c", in: second)
        await app.click("b", in: first)
        await app.click("d", in: second)
        #expect(first.back == app.agent("a"))
        #expect(second.back == app.agent("c"))
    }

    @Test func clickingAnAgentShownInAnotherWindowLeavesThisOnesHistoryAlone() async {
        let app = LeoHistoryFixture()
        let first = app.openWindow()
        let second = app.openWindow()
        await app.click("a", in: first)
        await app.click("b", in: first)
        await app.click("c", in: second)
        await app.click("c", in: first)
        #expect(first.back == app.agent("a"))
        #expect(first.forward == nil)
        #expect(second.back == nil)
    }
}
