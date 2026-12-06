import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

extension LeoDiffViewCommentTests {
    // MARK: Esc and Cancel with typed text ask first

    /// Records each time the sheet is asked and answers as told.
    @MainActor private final class Answers {
        var keep = true
        private(set) var asked = 0
        func ask() -> Bool {
            asked += 1
            return !keep
        }
    }

    private func typedBox(_ rig: LeoDiffViewRig, text: String) async throws -> (id: UUID, view: LeoCommentBoxView) {
        let model: LeoChangesModel = rig.changes.model
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig)))
        await waitForBox(rig, box.id)
        let view = try #require(shownBox(rig, box.id))
        if !text.isEmpty {
            view.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        return (box.id, view)
    }

    @Test func escapeClosesAnEmptyBoxWithoutAsking() async throws {
        let answers = Answers()
        let rig = await rig { $0.confirmDiscardComment = { _ in answers.ask() } }
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let box = try await typedBox(rig, text: "   ")

        box.view.textView.cancelOperation(nil)
        await leoWaitUntil { model.composers.isEmpty }

        #expect(model.composers.isEmpty)
        #expect(answers.asked == 0)
    }

    @Test func escapeWithTextAsksAndKeepRetainsTheWords() async throws {
        let answers = Answers()
        let rig = await rig { $0.confirmDiscardComment = { _ in answers.ask() } }
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let box = try await typedBox(rig, text: "a long thought")

        box.view.textView.cancelOperation(nil)
        await leoWaitUntil { answers.asked > 0 }
        for _ in 0..<50 { await Task.yield() }

        #expect(answers.asked == 1)
        #expect(model.composers.map(\.text) == ["a long thought"], "Keep leaves the box and its words alone")

        answers.keep = false
        box.view.textView.cancelOperation(nil)
        await leoWaitUntil { model.composers.isEmpty }
        #expect(answers.asked == 2)
        #expect(model.composers.isEmpty, "Discard closes it")
        #expect(model.draft.comments.isEmpty)
    }

    @Test func theCancelButtonAsksTheSameWayAsEscape() async throws {
        let answers = Answers()
        let rig = await rig { $0.confirmDiscardComment = { _ in answers.ask() } }
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let box = try await typedBox(rig, text: "words")

        box.view.cancelButton.performClick(nil)
        await leoWaitUntil { answers.asked > 0 }
        for _ in 0..<50 { await Task.yield() }

        #expect(answers.asked == 1)
        #expect(model.composers.map(\.text) == ["words"])
    }

    @Test func rewordingWithoutChangingAnythingCancelsWithoutAsking() async throws {
        let answers = Answers()
        let rig = await rig { $0.confirmDiscardComment = { _ in answers.ask() } }
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let comment = try #require(model.addComment(path: Self.path, side: .new, line: try firstAddedLine(rig), body: "as it was"))
        let box = try #require(model.editComposer(for: comment.id))
        await waitForBox(rig, box.id)
        let view = try #require(shownBox(rig, box.id))

        view.textView.cancelOperation(nil)
        await leoWaitUntil { model.composers.isEmpty }

        #expect(model.composers.isEmpty)
        #expect(answers.asked == 0, "nothing was lost, so nothing is asked")
        #expect(model.draft.comments.map(\.body) == ["as it was"])
    }
}
