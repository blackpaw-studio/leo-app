import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The diff's new side is the file's document: typing into it edits the file
/// every tab of it shows, and ⌘S saves through the document's conflict check.
@MainActor
struct LeoDiffEditingTests {
    private func type(_ text: String, into side: LeoDiffSide, at location: Int = 0) {
        side.textView.setSelectedRange(NSRange(location: location, length: 0))
        side.textView.insertText(text, replacementRange: NSRange(location: location, length: 0))
    }

    @Test func typingDirtiesAndShowsChip() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        let document = try await fixture.show()
        let new = try #require(fixture.controller.newSide)
        #expect(!fixture.controller.showsEditedChip)

        type("let typed = 1\n", into: new)
        #expect(document.buffer.text == "let typed = 1\n" + LeoDiffFixtures.new, "the keystrokes landed in the document")
        #expect(document.isDirty)
        #expect(fixture.controller.showsEditedChip, "Edited by you · unsaved")
        #expect(fixture.disk == LeoDiffFixtures.new, "nothing saved")
    }

    @Test func recomputes150msAfterLastKeystroke() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        try await fixture.show()
        let new = try #require(fixture.controller.newSide)

        type("let a = 1\n", into: new)
        type("let b = 2\n", into: new, at: ("let a = 1\n" as NSString).length)
        await leoWaitUntil { fixture.sleeper.pending == 1 }
        #expect(fixture.sleeper.pending == 1, "each keystroke restarts the one pause")
        #expect(fixture.controller.recomputeCount == 0)
        #expect(fixture.pauses.last == .milliseconds(150), "the pause is 150 ms after the last keystroke")

        fixture.sleeper.fire()
        await fixture.controller.settle()
        #expect(fixture.controller.recomputeCount == 1)
        let styles = try #require(fixture.controller.layout?.newStyles)
        #expect(styles.style(ofLine: 0) == .added && styles.style(ofLine: 1) == .added, "the typed lines show as added")
    }

    @Test func commandSSavesThroughConflictCheckAndTabShowsSameText() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        // An editor tab already shows the file.
        let tabDocument = try await fixture.document()
        let (_, tabView) = tabDocument.buffer.makeViewStack()
        let document = try await fixture.show()
        #expect(document === tabDocument)
        let new = try #require(fixture.controller.newSide)

        type("// reviewed\n", into: new)
        // ⌘S from the diff's text view goes up the responder chain to the diff.
        #expect(new.textView.tryToPerform(#selector(LeoDiffViewController.saveDocument(_:)), with: nil))
        await leoWaitUntil { !document.isDirty && !document.isBusy }
        #expect(fixture.disk == "// reviewed\n" + LeoDiffFixtures.new)
        #expect(tabView.string == fixture.disk, "the tab shows the saved text")

        // The agent writes the file; the next ⌘S doesn't overwrite it.
        let agent = "// the agent's version, longer than before\n" + LeoDiffFixtures.new
        try fixture.writeOnDisk(agent)
        type("// more\n", into: new)
        #expect(new.textView.tryToPerform(#selector(LeoDiffViewController.saveDocument(_:)), with: nil))
        await leoWaitUntil { document.diskState != .inSync && !document.isBusy }
        #expect(document.diskState == .changed, "the conflict is bannered")
        #expect(fixture.disk == agent, "the agent's file is untouched")
        await fixture.store.release(tabDocument)
    }

    @Test func readOnlyInCommitScopeAndInline() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        try await fixture.show()
        let editable = try #require(fixture.controller.newSide)
        #expect(editable.textView.isEditable, "All changes: the working file is editable")

        fixture.controller.show(LeoDiffFixtures.content(scope: .commit("abc1234")))
        let commit = try #require(fixture.controller.newSide)
        #expect(!commit.textView.isEditable, "one commit's version is read-only")
        #expect(fixture.controller.revertAvailability(at: 0) == .hidden, "one commit's hunks offer only Comment")

        // Inline is read-only through the same rule (its view arrives with its own step).
        let inline = LeoHunkActions.editReadOnlyReason(scope: .allChanges, isInline: true, hidesWhitespace: false, isLossyPath: false)
        #expect(inline == LeoHunkActions.inlineReason)
    }

    @Test func hideWhitespaceMakesTheDiffReadOnly() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        try await fixture.show()
        let new = try #require(fixture.controller.newSide)
        #expect(new.textView.isEditable)

        await fixture.rig.changes.model.setHideWhitespace(true)
        await leoWaitUntil { !new.textView.isEditable }
        #expect(!new.textView.isEditable)
        #expect(fixture.controller.revertAvailability(at: 0) == .disabled("Turn off Hide Whitespace to edit"))
    }

    @Test func lossyPathReadOnly() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        try await fixture.show(path: "Sources/caf\u{FFFD}.swift")
        let new = try #require(fixture.controller.newSide)
        #expect(!new.textView.isEditable)
        #expect(fixture.controller.revertAvailability(at: 0) == .disabled("This file name can't be used with git from Leo"))
    }
}
