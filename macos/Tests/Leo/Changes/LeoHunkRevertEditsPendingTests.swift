import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Typing while a clean Revert's save is still being written (a remote file):
/// the revert is on disk, the typing stays unsaved in the buffer, and the
/// notice says so instead of offering an Undo that can't work.
@MainActor
struct LeoHunkRevertEditsPendingTests {
    @Test(.timeLimit(.minutes(1))) func typingDuringTheSaveGetsNoUndo() async throws {
        let access = LeoGatedWriteAccess(LeoFileAccessor.local())
        let fixture = try LeoDiffDocumentRig(access: { access })
        defer { Task { await fixture.close() } }
        let document = try await fixture.show(scope: .uncommitted)
        await fixture.controller.settle()

        let revert = Task { await fixture.controller.revertHunk(at: 0) }
        await access.waitUntilWriting()
        let new = try #require(fixture.controller.newSide)
        new.typeAsOneEvent("// typed\n")
        access.release()
        await revert.value

        #expect(fixture.disk == LeoDiffFixtures.newWithFirstHunkReverted, "the revert was saved")
        #expect(document.buffer.text == "// typed\n" + LeoDiffFixtures.new && document.isDirty, "the typing stays, unsaved")
        #expect(fixture.controller.revertNotice == .editsPending)
        #expect(fixture.controller.revertNotice?.text == "Reverted on disk; your newer edits aren't saved")
        #expect(!fixture.controller.reverter.canUndo)
    }
}
