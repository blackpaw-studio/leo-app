import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A change-set publish that doesn't change the shown file's diff costs the view nothing, and a
/// view out of its window waits to be shown before working the new diff out.
@MainActor
struct LeoDiffViewPublishTests {
    static let first = "Sources/First.swift"
    static let second = "Sources/Second.swift"

    private func rig() async -> LeoDiffViewRig {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed(Self.first), LeoChangesFixtures.listed(Self.second)])
            state.loaded[Self.first] = LeoDiffFixtures.file(Self.first)
            state.loaded[Self.second] = LeoDiffFixtures.file(Self.second)
        }
        let rig = LeoDiffViewRig(source: source)
        await rig.changes.model.open()
        rig.controller.show(LeoDiffContent(
            file: LeoDiffFixtures.file(Self.first), scope: .allChanges, oldText: LeoDiffFixtures.old, newSide: .text(LeoDiffFixtures.new)))
        rig.layOut()
        return rig
    }

    @Test func aPublishThatTouchesOnlyOtherFilesDoesNotRelayout() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let relayouts = rig.controller.relayoutCount

        rig.changes.source.update {
            $0.loaded[Self.second] = LeoDiffFixtures.file(Self.second, old: LeoDiffFixtures.old, new: LeoDiffFixtures.old + "extra\n")
        }
        await rig.changes.model.refresh(.manual)
        for _ in 0..<50 { await Task.yield() }

        #expect(rig.controller.relayoutCount == relayouts, "the shown file's diff didn't change")
    }

    @Test func aChangeToTheShownFileLaysItOutOnce() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let relayouts = rig.controller.relayoutCount
        let changed = LeoDiffFixtures.file(Self.first, old: LeoDiffFixtures.old, new: LeoDiffFixtures.old + "extra\n")

        rig.changes.source.update { $0.loaded[Self.first] = changed }
        await rig.changes.model.refresh(.manual)
        for _ in 0..<50 { await Task.yield() }

        #expect(rig.controller.relayoutCount == relayouts + 1)
        #expect(rig.controller.content?.file == changed)
    }

    @Test func aViewOutOfItsWindowWaitsToBeShownBeforeWorkingTheNewDiffOut() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let relayouts = rig.controller.relayoutCount
        let changed = LeoDiffFixtures.file(Self.first, old: LeoDiffFixtures.old, new: LeoDiffFixtures.old + "extra\n")

        rig.window.contentView = nil
        rig.changes.source.update { $0.loaded[Self.first] = changed }
        await rig.changes.model.refresh(.manual)
        for _ in 0..<50 { await Task.yield() }
        #expect(rig.controller.relayoutCount == relayouts, "no layout while another tab is in front")
        #expect(rig.controller.recomputeCount == 0)
        #expect(rig.controller.content?.file == changed, "the file is kept for when it is shown")

        rig.window.contentView = rig.controller.view
        await leoWaitUntil { rig.controller.recomputeCount == 1 }
        #expect(rig.controller.recomputeCount == 1, "shown again: worked out once")
        #expect(rig.controller.relayoutCount == relayouts, "caught up by the off-main recompute, not a layout")
    }
}

/// A window resize only changes how tall the open comment boxes are; the diff isn't worked out again.
@MainActor
struct LeoDiffViewResizeCommentTests {
    static let path = "Sources/Value.swift"

    @Test func aWidthChangeWithABoxOpenOnlyResizesItsGap() async throws {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed(Self.path)])
            state.loaded[Self.path] = LeoDiffFixtures.file(Self.path)
        }
        let rig = LeoDiffViewRig(size: NSSize(width: 1200, height: 600), source: source)
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        await model.open()
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let line = try #require(model.files.first?.diff.hunks[0].lines.first { $0.kind == .added }?.newNumber)
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: line))
        model.setComposerText(box.id, String(repeating: "wrapping words ", count: 40))
        // A sent comment is a card: its height follows the width it wraps to (a box has a fixed one).
        try #require(model.submitComposer(box.id))
        await leoWaitUntil {
            if case .card? = rig.controller.commentItems.placed.first?.content { true } else { false }
        }
        rig.layOut()
        let card = try #require(rig.controller.commentItems.placed.first)
        let gapID = LeoSideBySideLayout.commentGapID(card.id.uuidString)
        func gapHeight() throws -> CGFloat {
            let new = try #require(rig.controller.newSide)
            return try #require(new.gapFrames(in: rig.controller.view)[gapID]).height
        }
        let wide = try gapHeight()
        let relayouts = rig.controller.relayoutCount
        let recomputes = rig.controller.recomputeCount

        rig.window.setContentSize(NSSize(width: 600, height: 600))
        rig.controller.view.frame = NSRect(origin: .zero, size: NSSize(width: 600, height: 600))
        rig.layOut()

        #expect(try gapHeight() > wide, "the card wraps to the narrower width, so its gap is taller")
        #expect(rig.controller.relayoutCount == relayouts, "no diff worked out again on the main actor")
        #expect(rig.controller.recomputeCount == recomputes)
    }
}
