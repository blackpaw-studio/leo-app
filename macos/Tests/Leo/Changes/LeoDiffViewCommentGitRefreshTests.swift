import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A new HEAD or index rebuilds the hunk headers only: an open comment box keeps its view, its
/// words and its place, in either mode.
@MainActor
struct LeoDiffViewCommentGitRefreshTests {
    private let comments = LeoDiffViewCommentTests()

    private func box(in rig: LeoDiffViewRig, id: UUID) throws -> LeoCommentBoxView {
        try #require(rig.descendants().first { ($0 as? LeoCommentBoxView)?.composerID == id } as? LeoCommentBoxView)
    }

    @Test(arguments: [LeoDiffViewController.ViewMode.sideBySide, .inline])
    func anIndexChangeKeepsAnOpenBoxAndItsText(mode: LeoDiffViewController.ViewMode) async throws {
        let rig = await comments.rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let composer = try #require(model.openComposer(path: LeoDiffViewCommentTests.path, side: .new, line: try comments.firstAddedLine(rig)))
        await comments.waitForBox(rig, composer.id)
        if mode == .inline {
            rig.controller.setViewMode(.inline)
            rig.layOut()
        }
        let before = try box(in: rig, id: composer.id)
        before.textView.insertText("half a thought", replacementRange: NSRange(location: NSNotFound, length: 0))
        let head = rig.controller.content?.headText

        rig.controller.setGitTexts(head: head, index: "an index text")
        rig.controller.setGitTexts(head: "a new HEAD", index: "another index text")
        rig.layOut()

        let after = try box(in: rig, id: composer.id)
        #expect(after === before, "the same box, not a rebuilt one")
        #expect(after.text == "half a thought")
        #expect(model.composers.map(\.text) == ["half a thought"])
        #expect(rig.controller.commentItems.placed.contains { $0.id == composer.id })
    }
}
