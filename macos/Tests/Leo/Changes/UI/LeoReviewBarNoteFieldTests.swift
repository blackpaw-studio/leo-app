import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The bar's note field follows the saved note: when Send or Discard clears it, the field is empty
/// and the next keystroke starts from nothing instead of saving the old words back.
@MainActor
struct LeoReviewBarNoteFieldTests {
    private typealias Rig = LeoChangesDiffHostTests.Rig

    private func type(_ text: String, into bar: LeoReviewBarView, in window: NSWindow) throws {
        if bar.noteField.currentEditor() == nil { window.makeFirstResponder(bar.noteField) }
        let editor = try #require(bar.noteField.currentEditor() as? NSTextView)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func openRig() async throws -> (Rig, LeoChangesModel, Int) {
        let rig = try Rig()
        let model: LeoChangesModel = rig.changes.model
        await model.open()
        await leoWaitUntil { rig.host.shownPath == LeoChangesDiffHostTests.first }
        await rig.host.settle()
        let line = try #require(model.files.first?.diff.hunks.first?.lines.first { $0.kind == .added }?.newNumber)
        return (rig, model, line)
    }

    @Test func theNoteFieldIsEmptyAfterSend() async throws {
        let (rig, model, line) = try await openRig()
        _ = try #require(model.addComment(path: LeoChangesDiffHostTests.first, side: .new, line: line, body: "why"))
        let bar = rig.host.reviewBar
        await leoWaitUntil { !bar.isHidden }
        try type("overall", into: bar, in: rig.window)
        #expect(model.draft.note == "overall")

        await model.sendReview()
        await leoWaitUntil { bar.noteField.stringValue.isEmpty }

        #expect(model.draft.note.isEmpty)
        #expect(bar.noteField.stringValue.isEmpty)
        #expect((bar.noteField.currentEditor() as? NSTextView)?.string ?? "" == "")
        try type("x", into: bar, in: rig.window)
        #expect(model.draft.note == "x", "a keystroke after Send starts a new note")
        await rig.close()
    }

    @Test func theNoteFieldIsEmptyAfterAConfirmedDiscard() async throws {
        let (rig, model, line) = try await openRig()
        _ = try #require(model.addComment(path: LeoChangesDiffHostTests.first, side: .new, line: line, body: "why"))
        let bar = rig.host.reviewBar
        await leoWaitUntil { !bar.isHidden }
        try type("overall", into: bar, in: rig.window)

        let discarded = await model.discardReview { _ in true }
        #expect(discarded)
        await leoWaitUntil { bar.noteField.stringValue.isEmpty }

        #expect(bar.noteField.stringValue.isEmpty)
        #expect((bar.noteField.currentEditor() as? NSTextView)?.string ?? "" == "")
        try type("y", into: bar, in: rig.window)
        #expect(model.draft.note == "y")
        await rig.close()
    }
}
