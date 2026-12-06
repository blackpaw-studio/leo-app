import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

extension LeoDiffViewCommentTests {
    // MARK: A box without a gap is listed, not hidden

    @Test func aBoxWhoseLineTheViewNoLongerShowsIsListedInTheOutdatedStripWithItsText() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let line = try firstAddedLine(rig)
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: line))
        model.setComposerText(box.id, "keep this")
        await waitForBox(rig, box.id)

        // Hide Whitespace (or a re-diff) leaves the view without that line's change: git's hunks no longer name it.
        rig.controller.show(LeoDiffFixtures.content(hunks: [], old: LeoDiffFixtures.old, shown: LeoDiffFixtures.old))
        rig.layOut()
        await leoWaitUntil { rig.controller.commentItems.outdated.map(\.id) == [box.id] }
        rig.layOut()

        #expect(rig.controller.commentItems.outdated.map(\.id) == [box.id])
        #expect(rig.controller.commentItems.placed.isEmpty)
        let view = try #require(shownBox(rig, box.id), "the box is in the strip, not hidden")
        #expect(view.text == "keep this")
        #expect(model.composers.map(\.text) == ["keep this"], "the model still has the draft")

        // The line comes back (Hide Whitespace off): the box goes back under it.
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        await leoWaitUntil { rig.controller.commentItems.placed.map(\.id) == [box.id] }
        #expect(rig.controller.commentItems.placed.map(\.id) == [box.id])
        #expect(rig.controller.commentItems.outdated.isEmpty)
    }
}
