import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Comment boxes in the diff view: each sits in a gap that opens on both sides, over the half it
/// belongs to, and the hunks around it still navigate.
@MainActor
struct LeoDiffViewCommentTests {
    static let path = "Sources/Value.swift"

    func rig(size: NSSize = NSSize(width: 1000, height: 420), configure: (inout LeoDiffViewDependencies) -> Void = { _ in }) async -> LeoDiffViewRig {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed(Self.path)])
            state.loaded[Self.path] = LeoDiffFixtures.file(Self.path)
        }
        let rig = LeoDiffViewRig(size: size, source: source, configure: configure)
        await rig.changes.model!.open()
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        return rig
    }

    func waitForBox(_ rig: LeoDiffViewRig, _ id: UUID) async {
        await leoWaitUntil { rig.controller.commentItems.placed.contains { $0.id == id } }
        rig.layOut()
    }

    /// The new line numbers of the fixture's first hunk's added lines.
    func firstAddedLine(_ rig: LeoDiffViewRig, hunk: Int = 0) throws -> Int {
        let model: LeoChangesModel = rig.changes.model
        let file = try #require(model.files.first)
        return try #require(file.diff.hunks[hunk].lines.first { $0.kind == .added }?.newNumber)
    }

    @Test func aBoxOpensInAGapOnBothSidesOverItsOwnHalf() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let line = try firstAddedLine(rig)
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: line))
        await waitForBox(rig, box.id)

        let gapID = LeoSideBySideLayout.commentGapID(box.id.uuidString)
        let layout = try #require(rig.controller.layout)
        let expected = LeoCommentBoxView.height + 2 * LeoCommentOverlays.gapMargin
        #expect(layout.old.gaps.first { $0.id == gapID }?.height == expected)
        #expect(layout.new.gaps.first { $0.id == gapID }?.height == expected)

        let view = try #require(rig.descendants().first { ($0 as? LeoCommentBoxView)?.composerID == box.id } as? LeoCommentBoxView)
        let new = try #require(rig.controller.newSide)
        let old = try #require(rig.controller.oldSide)
        let layer = try #require(view.superview)
        let gap = try #require(new.gapFrames(in: layer)[gapID])
        // Absolute: the box starts one margin below the gap's top and fills it down to one margin above its bottom.
        #expect(abs(view.frame.minY - (gap.minY + LeoCommentOverlays.gapMargin)) <= 1)
        #expect(abs(view.frame.height - LeoCommentBoxView.height) <= 1)
        // On the new half only: right of the old half's container.
        let newHalf = new.container.convert(new.container.bounds, to: layer)
        let oldHalf = old.container.convert(old.container.bounds, to: layer)
        #expect(view.frame.minX >= newHalf.minX)
        #expect(view.frame.maxX <= newHalf.maxX)
        #expect(view.frame.minX >= oldHalf.maxX)
        #expect(!view.isHidden)
    }

    @Test func aBoxKeepsClearOfTheDiffsVerticalScroller() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig)))
        await waitForBox(rig, box.id)

        let view = try #require(shownBox(rig, box.id))
        let new = try #require(rig.controller.newSide)
        let layer = try #require(view.superview)
        let half = new.container.convert(new.container.bounds, to: layer)
        // The scroller's strip is measured for the style in use, not assumed.
        let scrollerStrip = NSScroller.scrollerWidth(for: .regular, scrollerStyle: new.scrollView.scrollerStyle)
        #expect(view.frame.maxX <= half.maxX - scrollerStrip + 0.5)
    }

    @Test func anOldSideBoxSitsOnTheOldHalf() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let file = try #require(model.files.first)
        let removed = try #require(file.diff.hunks[0].lines.first { $0.kind == .removed }?.oldNumber)
        let box = try #require(model.openComposer(path: Self.path, side: .old, line: removed))
        await waitForBox(rig, box.id)

        let view = try #require(rig.descendants().first { ($0 as? LeoCommentBoxView)?.composerID == box.id })
        let layer = try #require(view.superview)
        let old = try #require(rig.controller.oldSide)
        let oldHalf = old.container.convert(old.container.bounds, to: layer)
        #expect(view.frame.minX >= oldHalf.minX && view.frame.maxX <= oldHalf.maxX)
    }

    @Test func addingTurnsTheBoxIntoACardInTheSameGap() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig)))
        await waitForBox(rig, box.id)
        model.setComposerText(box.id, "Why three lines?")
        model.submitComposer(box.id)

        let comment = try #require(model.draft.comments.first)
        await leoWaitUntil {
            if case .card = rig.controller.commentItems.placed.first?.content { return true }
            return false
        }
        rig.layOut()

        #expect(rig.descendants().contains { ($0 as? LeoCommentCardView)?.commentID == comment.id })
        #expect(!rig.descendants().contains { $0 is LeoCommentBoxView })
        let gapID = LeoSideBySideLayout.commentGapID(comment.id.uuidString)
        let layout = try #require(rig.controller.layout)
        let height = layout.new.gaps.first { $0.id == gapID }?.height
        #expect(height != nil && height == layout.old.gaps.first { $0.id == gapID }?.height)
    }

    @Test func anOutdatedCommentIsListedAboveTheDiff() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        var comment = try #require(model.addComment(path: Self.path, side: .new, line: try firstAddedLine(rig), body: "gone soon"))
        // The agent rewrites the file so the line is not there any more.
        let rewritten = LeoDiffFixtures.file(Self.path, old: LeoDiffFixtures.old, new: LeoDiffFixtures.old + "extra\n")
        rig.changes.source.update { $0.loaded[Self.path] = rewritten }
        await model.refresh(.manual)
        comment = try #require(model.draft.comments.first)
        #expect(comment.isOutdated)

        await leoWaitUntil { rig.controller.commentItems.outdated.map(\.id) == [comment.id] }
        rig.layOut()

        let card = try #require(rig.descendants().first { ($0 as? LeoCommentCardView)?.commentID == comment.id })
        #expect(card.superview is NSStackView, "outdated comments stack above the diff, not in a gap")
        #expect(!card.isHidden)
        // Above the diff: the view is not flipped, so higher is further up.
        let container = try #require(rig.controller.newSide?.container)
        let cardFrame = card.convert(card.bounds, to: rig.controller.view)
        let diffTop = container.convert(container.bounds, to: rig.controller.view).maxY
        #expect(cardFrame.minY >= diffTop - 1)
    }

    @Test func hunkNavigationWalksEveryHunkWithBoxesOpen() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let hunkCount = try #require(model.files.first?.diff.hunks.count)
        #expect(hunkCount >= 3)
        // A box below the first and the third hunk, so every later header sits further down.
        let ids = try [0, 2].map { hunk -> UUID in
            let line = try firstAddedLine(rig, hunk: hunk)
            return try #require(model.openComposer(path: Self.path, side: .new, line: line)).id
        }
        for id in ids { await waitForBox(rig, id) }

        // Next walks 0, 1, 2 (the boxes' room is counted); the last hunks may not scroll to the top of a short document.
        rig.controller.showHunk(0)
        rig.layOut()
        var visited = [rig.controller.currentHunk]
        for _ in 1..<3 {
            rig.controller.showNextHunk()
            rig.layOut()
            visited.append(rig.controller.currentHunk)
        }
        #expect(visited == [0, 1, 2])
        // Hunk 2 sits below two boxes' worth of gap and still has its header at the top.
        let header = try #require(rig.controller.hunkHeaderView(at: 2))
        #expect(abs(header.frame.minY) <= LeoEditorViewStack.anchorTolerance)

        for index in [1, 0] {
            rig.controller.showPreviousHunk()
            rig.layOut()
            #expect(rig.controller.currentHunk == index)
        }
    }

    @Test func inlineHunkLinesAreUnmovedByOpenBoxes() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        rig.controller.setViewMode(.inline)
        rig.layOut()
        let before = try #require(rig.controller.inline.document?.hunkLines)

        let ids = try [0, 2].map { hunk -> UUID in
            try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig, hunk: hunk))).id
        }
        await leoWaitUntil { ids.allSatisfy { rig.controller.inline.commentView(for: $0) != nil } }
        rig.layOut()

        let inline = rig.controller.inline
        let document = try #require(inline.document)
        // Boxes are gaps after their own lines: no hunk's first line moves, and each box is a gap.
        #expect(document.hunkLines == before)
        #expect(document.projection.gaps.filter { $0.id.hasPrefix("comment-") }.count == 2)

        // And navigating still lands each header at the top.
        inline.showHunk(0)
        for index in 1..<3 {
            inline.showNextHunk()
            #expect(inline.currentHunk == index)
        }
        let header = try #require(inline.hunkHeaderView(at: 2))
        #expect(abs(header.frame.minY) <= LeoEditorViewStack.anchorTolerance)
    }

    @Test func aGutterClickOpensABoxOnAHunkLineAndNotOnUnchangedOnes() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let new = try #require(rig.controller.newSide)
        let line = try firstAddedLine(rig)

        rig.controller.openComment(side: .new, line: line)
        #expect(model.composers.count == 1)
        // Line 1 is far above the first hunk: unchanged, never commentable.
        rig.controller.openComment(side: .new, line: 1)
        #expect(model.composers.count == 1)
        _ = new
    }

    /// The copy of a box the user can see: each mode has its own views for the same comment.
    func shownBox(_ rig: LeoDiffViewRig, _ id: UUID) -> LeoCommentBoxView? {
        rig.descendants().compactMap { $0 as? LeoCommentBoxView }.first { $0.composerID == id && !$0.isHiddenOrHasHiddenAncestor }
    }
}
