import Testing

@testable import Ghostty
@testable import LeoKit

/// A pane dragged to another window: what each window then shows is where
/// its Back / Forward starts from, though nobody asked for either.
@MainActor struct LeoHistoryMoveTests {
    /// `handle`'s pane dragged from `source` into `destination`: the host
    /// shows what it now shows in each and reports the handle's move.
    private func drag(
        _ handle: AttachmentHandle, from source: LeoWindowSession, leaving neighbour: AttachmentHandle?,
        into destination: LeoWindowSession, in fixture: LeoHistoryFixture
    ) async {
        let moved = AttachmentHandle(surfaceID: handle.surfaceID, windowID: destination.id)
        fixture.host.showByHost(neighbour, in: source.id)
        fixture.host.showByHost(moved, in: destination.id)
        await fixture.host.emitAndWait(.moved(from: handle, to: moved))
    }

    /// `shell`'s terminal row dragged into a window of its own.
    private func dragOut(
        _ shell: AttachmentHandle, from source: LeoWindowSession, leaving neighbour: AttachmentHandle?,
        in fixture: LeoHistoryFixture
    ) async -> LeoWindowSession {
        let destination = fixture.openWindow()
        source.terminals.remove(shell.surfaceID)
        destination.terminals.add(shell.surfaceID, title: "zsh")
        await drag(shell, from: source, leaving: neighbour, into: destination, in: fixture)
        return destination
    }

    /// Opens a file in the pane `window` has on screen and types into it.
    private func typeUnsaved(in window: LeoWindowSession, _ sandbox: LeoFileSandbox) async throws -> LeoRowPane {
        let pane = window.panes.active
        try await pane.tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file("\(window.id.rawValue).txt", "saved")))
        pane.tabs.document?.edit("unsaved")
        try #require(pane.hasUnsavedEdits)
        return pane
    }

    @Test func draggingAnAgentOutLeavesItsUnsavedEditorOnScreen() async throws {
        try await withLeoFileSandbox(.local) { sandbox, files in
            let fixture = LeoHistoryFixture()
            let source = fixture.openWindow(files: files)
            await fixture.click("a", in: source)
            let pane = try await typeUnsaved(in: source, sandbox)
            let agent = try #require(fixture.host.shownHandle(in: source.id))

            await drag(agent, from: source, leaving: nil, into: fixture.openWindow(), in: fixture)

            #expect(source.panes.active === pane)
            await source.panes.releaseAll()
        }
    }

    @Test func draggingIntoAWindowLeavesItsUnsavedEditorOnScreen() async throws {
        try await withLeoFileSandbox(.local) { sandbox, files in
            let fixture = LeoHistoryFixture()
            let source = fixture.openWindow()
            await fixture.click("a", in: source)
            let agent = try #require(fixture.host.shownHandle(in: source.id))
            let destination = fixture.openWindow(files: files)
            await fixture.click("b", in: destination)
            let pane = try await typeUnsaved(in: destination, sandbox)

            // Dropped ahead of `b`, so the dragged agent is what the host names.
            await drag(agent, from: source, leaving: nil, into: destination, in: fixture)

            #expect(destination.panes.active === pane)
            await destination.panes.releaseAll()
        }
    }

    @Test func theRowDraggedIntoANewWindowIsWhereBackReturns() async {
        let fixture = LeoHistoryFixture()
        let source = fixture.openWindow()
        let shell = await fixture.newTerminal(in: source)
        let destination = await dragOut(shell, from: source, leaving: nil, in: fixture)

        await fixture.click("a", in: destination)

        #expect(destination.back == .terminal(shell.surfaceID))
    }

    @Test func theRowLeftBehindByADragIsWhereBackReturns() async {
        let fixture = LeoHistoryFixture()
        let source = fixture.openWindow()
        // `kept` is not the step before the dragged row, so only its being
        // what's left on screen puts it behind the next click.
        let kept = await fixture.newTerminal(in: source)
        await fixture.click("a", in: source)
        let dragged = await fixture.newTerminal(in: source)
        _ = await dragOut(dragged, from: source, leaving: kept, in: fixture)

        await fixture.click("b", in: source)

        #expect(source.back == .terminal(kept.surfaceID))
    }
}
