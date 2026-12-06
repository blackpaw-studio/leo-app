import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Which comment view takes the caret: the one in the mode shown.
extension LeoDiffViewCommentTests {
    @Test func theBoxInTheShownModeTakesTheCaret() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        // The inline view has been shown once, so it keeps its own comment views while side by side is back.
        rig.controller.setViewMode(.inline)
        rig.layOut()
        rig.controller.setViewMode(.sideBySide)
        rig.layOut()

        let sideBySide = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig)))
        await waitForBox(rig, sideBySide.id)
        let first = try #require(shownBox(rig, sideBySide.id))
        await leoWaitUntil { rig.window.firstResponder === first.textView }
        for _ in 0..<50 { await Task.yield() }
        #expect(rig.window.firstResponder === first.textView, "side by side: the box in view has the caret, not the inline copy")

        rig.controller.setViewMode(.inline)
        rig.layOut()
        let inline = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig, hunk: 2)))
        await leoWaitUntil { rig.controller.inline.commentView(for: inline.id) != nil }
        rig.layOut()
        let second = try #require(rig.controller.inline.commentView(for: inline.id) as? LeoCommentBoxView)
        await leoWaitUntil { rig.window.firstResponder === second.textView }
        for _ in 0..<50 { await Task.yield() }
        #expect(rig.window.firstResponder === second.textView, "inline: the inline box has the caret")
    }

    @Test func theHiddenModeKeepsNoCommentViewsSoItCannotTakeTheCaret() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        rig.controller.setViewMode(.inline)
        rig.layOut()
        rig.controller.setViewMode(.sideBySide)
        rig.layOut()

        let box = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig)))
        await waitForBox(rig, box.id)
        for _ in 0..<50 { await Task.yield() }

        #expect(rig.controller.inline.commentView(for: box.id) == nil, "the inline view is hidden: it draws no boxes and takes no focus")
        #expect(shownBox(rig, box.id) != nil)
    }
}
