import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A hunk's Revert: a clean file is reverted and saved at once (conflict-
/// checked, with Undo until the file changes again); a dirty buffer gets an
/// ordinary undoable edit and nothing is saved. Nothing is ever written over
/// a file that changed since the diff was worked out.
@MainActor
struct LeoHunkRevertTests {
    /// The first fixture hunk (line 10 became three lines) reverted, in Uncommitted (the old side is HEAD).
    @Test func cleanRevertSavesAndOffersUndo() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        let document = try await fixture.show(scope: .uncommitted)
        await fixture.controller.settle()
        #expect(fixture.controller.hunkHeaderView(at: 0)?.revertButton.isEnabled == true)

        await fixture.controller.revertHunk(at: 0)
        #expect(fixture.disk == LeoDiffFixtures.newWithFirstHunkReverted, "saved at once")
        #expect(document.buffer.text == fixture.disk)
        #expect(!document.isDirty)
        #expect(fixture.controller.revertNotice == .reverted, "Reverted · Undo")
    }

    @Test func undoSavesWithConflictCheck() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        let document = try await fixture.show(scope: .uncommitted)

        await fixture.controller.revertHunk(at: 0)
        try #require(fixture.controller.revertNotice == .reverted)
        await fixture.controller.undoRevert()
        #expect(fixture.disk == LeoDiffFixtures.new, "Undo saved the text from before")
        #expect(document.buffer.text == LeoDiffFixtures.new && !document.isDirty)
        #expect(fixture.controller.revertNotice == nil)

        // Revert again; the agent writes the file before Undo (no focus check ran).
        await fixture.controller.settle()
        await fixture.controller.revertHunk(at: 0)
        try #require(fixture.controller.revertNotice == .reverted)
        let agent = "// the agent's version\n" + LeoDiffFixtures.new
        try fixture.writeOnDisk(agent)
        await fixture.controller.undoRevert()
        #expect(fixture.disk == agent, "Undo never writes over a file that changed")
        #expect(document.diskState == .changed)
    }

    @Test func undoGoneAfterFileChanges() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        let document = try await fixture.show(scope: .uncommitted)
        await fixture.controller.revertHunk(at: 0)
        try #require(fixture.controller.revertNotice == .reverted)

        let agent = "// the agent's version\n" + LeoDiffFixtures.newWithFirstHunkReverted
        try fixture.writeOnDisk(agent)
        #expect(await document.checkDisk() == .reloaded)
        #expect(fixture.controller.revertNotice == nil, "the file changed: no Undo")
        await fixture.controller.undoRevert()
        #expect(fixture.disk == agent)
    }

    @Test func cleanRevertNeverWritesOverAChangedFile() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        let document = try await fixture.show(scope: .uncommitted)
        // The agent writes the file; the buffer hasn't looked yet.
        let agent = "// the agent's version\n" + LeoDiffFixtures.new
        try fixture.writeOnDisk(agent)

        await fixture.controller.revertHunk(at: 0)
        #expect(fixture.disk == agent)
        #expect(document.diskState == .changed)
        #expect(fixture.controller.revertNotice != .reverted)
    }

    @Test func dirtyRevertIsUndoableNoSave() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        let document = try await fixture.show(scope: .uncommitted)
        let new = try #require(fixture.controller.newSide)
        new.typeAsOneEvent("// typed\n")
        try #require(document.isDirty)

        // Reverted from the diff worked out before the keystroke: the hunk moved down a line.
        await fixture.controller.revertHunk(at: 0)
        #expect(document.buffer.text == "// typed\n" + LeoDiffFixtures.newWithFirstHunkReverted)
        #expect(fixture.disk == LeoDiffFixtures.new, "nothing saved")
        #expect(fixture.controller.revertNotice == nil)

        document.buffer.undoManager.undo()
        #expect(document.buffer.text == "// typed\n" + LeoDiffFixtures.new, "one undo takes the revert back, and only it")
    }

    @Test func noLongerAppliesOffersOpenInEditor() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        let document = try await fixture.show(scope: .uncommitted)
        // The hunk's lines change before the diff is worked out again.
        document.buffer.setText(LeoDiffFixtures.new.replacingOccurrences(of: "let tenB = 10", with: "let tenB = 11"))

        await fixture.controller.revertHunk(at: 0)
        #expect(fixture.controller.revertNotice == .noLongerApplies, "This hunk no longer applies. Open in Editor")
        #expect(fixture.disk == LeoDiffFixtures.new)
        fixture.controller.openRevertNoticeInEditor()
        #expect(fixture.opened == ["Sources/Value.swift:10"])
    }

    @Test func stagedRevertDisabledUnstageFirst() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        // The index has the whole change: every hunk is staged.
        try await fixture.show(scope: .uncommitted, indexText: LeoDiffFixtures.new)
        await fixture.controller.settle()
        #expect(fixture.controller.revertAvailability(at: 0) == .disabled("Unstage first"))
        let button = try #require(fixture.controller.hunkHeaderView(at: 0)?.revertButton)
        #expect(!button.isEnabled)
        #expect(button.toolTip == "Unstage first")

        await fixture.controller.revertHunk(at: 0)
        #expect(fixture.disk == LeoDiffFixtures.new, "nothing reverted")
    }

    /// Fail closed: an index that couldn't be read might hold the hunk.
    @Test func unknownStageStateDisablesRevert() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        try await fixture.show(scope: .uncommitted, indexText: .some(nil))
        await fixture.controller.settle()
        let reason = LeoDiffEditRule.stageUnknownReason
        #expect(fixture.controller.revertAvailability(at: 0) == .disabled(reason))
        #expect(fixture.controller.hunkHeaderView(at: 0)?.revertButton.toolTip == reason)

        await fixture.controller.revertHunk(at: 0)
        #expect(fixture.disk == LeoDiffFixtures.new, "nothing reverted")
    }
}
