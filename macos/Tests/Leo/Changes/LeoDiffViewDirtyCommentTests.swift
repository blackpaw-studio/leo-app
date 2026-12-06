import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A comment is written against git's numbering of the file, so a buffer with unsaved edits can't
/// take a new one; the ones already placed follow their lines as the buffer changes.
@MainActor
struct LeoDiffViewDirtyCommentTests {
    static let path = "Sources/Value.swift"

    private func source() -> LeoFakeChangesSource {
        LeoFakeChangesSource { state in
            state.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed(Self.path)])
            state.loaded[Self.path] = LeoDiffFixtures.file(Self.path)
        }
    }

    private func firstAddedLine(_ model: LeoChangesModel) throws -> Int {
        try #require(model.files.first?.diff.hunks[0].lines.first { $0.kind == .added }?.newNumber)
    }

    @Test func commentIsDisabledOnADirtyBuffer() async throws {
        let fixture = try LeoDiffDocumentRig(source: source())
        defer { Task { await fixture.close() } }
        let model: LeoChangesModel = fixture.rig.changes.model
        await model.open()
        try await fixture.show(path: Self.path)
        let line = try firstAddedLine(model)
        func comment() throws -> LeoHunkActionItem? {
            let shown = try #require(fixture.controller.content)
            return fixture.controller.actionItems(for: 0, content: shown).first { $0.action == .comment }
        }
        #expect(try comment()?.isEnabled == true)

        try #require(fixture.controller.newSide).typeAsOneEvent("let typed = 1\n")
        await leoWaitUntil { fixture.controller.content?.document?.isDirty == true }

        #expect(try comment()?.isEnabled == false)
        #expect(try comment()?.disabledReason == LeoHunkActions.saveToCommentReason)
        // The gutter click and the header's button obey the same rule.
        fixture.controller.openComment(side: .new, line: line + 1)
        fixture.controller.perform(.comment, hunk: 0)
        #expect(model.composers.isEmpty)
    }

    @Test func typingAboveABoxMovesItWithItsLineAndKeepsItsText() async throws {
        let rig = LeoDiffViewRig(source: source())
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        await model.open()
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let line = try firstAddedLine(model)
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: line))
        model.setComposerText(box.id, "keep these words")
        await leoWaitUntil { rig.controller.commentItems.placed.first?.line == line }
        rig.layOut()

        let new = try #require(rig.controller.newSide)
        new.buffer.setText((1...5).map { "let typed\($0) = \($0)\n" }.joined() + new.buffer.text)
        rig.controller.relayout()
        await rig.controller.settle()
        #expect(rig.controller.layout?.newStyles.style(ofLine: 0) == .added, "the shown diff has the typed lines")
        await leoWaitUntil { rig.controller.commentItems.placed.first?.line == line + 5 }
        rig.layOut()

        #expect(rig.controller.commentItems.placed.first?.line == line + 5, "the box moved down with its line")
        #expect(model.composers.map(\.text) == ["keep these words"])
        let gapID = LeoSideBySideLayout.commentGapID(box.id.uuidString)
        #expect(rig.controller.layout?.new.gaps.contains { $0.id == gapID } == true, "its gap is below the moved line")
        #expect(model.draft.comments.first?.lineText == model.composers.first?.lineText, "the stored anchor text is what was snapshotted")

        // After saving, the review's own re-anchoring finds the same line.
        let typed = new.buffer.text
        rig.changes.source.update { $0.loaded[Self.path] = LeoDiffFixtures.file(Self.path, old: LeoDiffFixtures.old, new: typed) }
        await model.refresh(.manual)
        #expect(model.draft.comments.first?.line == line + 5)
        await leoWaitUntil { rig.controller.commentItems.placed.first?.line == line + 5 }
        #expect(rig.controller.commentItems.placed.first?.line == line + 5)
    }
}
