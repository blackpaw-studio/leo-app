import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Reading what an agent's terminal shows in a window, for the chat's live
/// terminal strip: only while that agent's own attach is on screen there.
@MainActor struct LeoAttachShownTerminalTests {
    private let identity = LeoAgentIdentity(host: .local, name: "worker")
    private let other = LeoAgentIdentity(host: .local, name: "other")
    private let origin = LeoWindowID()

    private func makeCoordinator(host: FakeAttachContentHost) -> LeoAttachCoordinator {
        LeoAttachCoordinator(host: host, executable: { "/leo" }, report: { _ in }, lifecycleEventHandled: { host.acknowledge($0) })
    }

    @Test func readsTheTextOfTheAttachShownInThatWindow() async throws {
        let host = FakeAttachContentHost()
        let coordinator = makeCoordinator(host: host)
        await coordinator.attach(identity: identity, from: origin, disposition: .content)
        host.visibleTexts[try #require(host.handles.last)] = "● Reading files\n> "
        #expect(coordinator.shownTerminalText(of: identity, in: origin) == "● Reading files\n> ")
        #expect(coordinator.shownHandle(of: identity, in: origin) == host.handles.last)
    }

    @Test func nothingAfterTheProcessExited() async throws {
        let host = FakeAttachContentHost()
        let coordinator = makeCoordinator(host: host)
        await coordinator.attach(identity: identity, from: origin, disposition: .content)
        let handle = try #require(host.handles.last)
        host.visibleTexts[handle] = "text"
        await host.emitAndWait(.processExited(handle))
        #expect(coordinator.shownTerminalText(of: identity, in: origin) == nil)
        #expect(coordinator.shownHandle(of: identity, in: origin) == nil)
    }

    @Test func nothingForAnotherWindow() async throws {
        let host = FakeAttachContentHost()
        let coordinator = makeCoordinator(host: host)
        await coordinator.attach(identity: identity, from: origin, disposition: .content)
        host.visibleTexts[try #require(host.handles.last)] = "text"
        #expect(coordinator.shownTerminalText(of: identity, in: LeoWindowID()) == nil)
    }

    @Test func nothingWhileTheAgentIsHiddenInTheLivePool() async throws {
        let host = FakeAttachContentHost()
        let coordinator = makeCoordinator(host: host)
        await coordinator.attach(identity: identity, from: origin, disposition: .content)
        let hidden = try #require(host.handles.last)
        host.visibleTexts[hidden] = "text"
        await coordinator.attach(identity: other, from: origin, disposition: .content)
        #expect(coordinator.shownTerminalText(of: identity, in: origin) == nil)
        #expect(coordinator.shownHandle(of: other, in: origin) != nil)
    }

    @Test func nothingForAnAgentNeverAttached() async {
        let coordinator = makeCoordinator(host: FakeAttachContentHost())
        #expect(coordinator.shownTerminalText(of: identity, in: origin) == nil)
    }

    /// A dispatch subagent is never the agent, so showing one is not showing the agent's terminal.
    @Test func aShownDispatchIsNotTheAgentsTerminal() async throws {
        let host = FakeAttachContentHost()
        let coordinator = makeCoordinator(host: host)
        let dispatch = LeoAgentIdentity.dispatch(host: .local, id: "d1", title: nil)
        await coordinator.attach(identity: dispatch, from: origin, disposition: .content)
        host.visibleTexts[try #require(host.handles.last)] = "text"
        #expect(coordinator.shownTerminalText(of: LeoAgentIdentity(host: .local, name: dispatch.name), in: origin) == nil)
    }
}
