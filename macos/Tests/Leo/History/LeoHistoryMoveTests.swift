import Testing

@testable import Ghostty

/// A pane dragged to another window: what each window then shows is where
/// its Back / Forward starts from, though nobody asked for either.
@MainActor struct LeoHistoryMoveTests {
    /// `shell`, shown in `source`, dragged into a window of its own. The host
    /// moves the row and reports the handle's move.
    private func dragOut(
        _ shell: AttachmentHandle, from source: LeoWindowSession, leaving neighbour: AttachmentHandle?,
        in fixture: LeoHistoryFixture
    ) async -> LeoWindowSession {
        let destination = fixture.openWindow()
        let moved = AttachmentHandle(surfaceID: shell.surfaceID, windowID: destination.id)
        fixture.host.showByHost(neighbour, in: source.id)
        fixture.host.showByHost(moved, in: destination.id)
        source.terminals.remove(shell.surfaceID)
        destination.terminals.add(moved.surfaceID, title: "zsh")
        await fixture.host.emitAndWait(.moved(from: shell, to: moved))
        return destination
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
