import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The side-by-side diff view: two engine views of the file's two versions,
/// aligned by the layout's projections and scrolled together. Positions are
/// read from TextKit's selection geometry, never from the layout's own sums.
@MainActor
struct LeoDiffViewControllerTests {
    /// Layout sums of whole-point heights in floats; never a line's worth.
    private static let tolerance: CGFloat = 1

    // MARK: - Alignment

    @Test func pairedLinesShareYAfterScroll() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let new = try #require(rig.controller.newSide)

        let top = try rig.expectPairsLevel("at the top")
        #expect(top.all > 5 && top.changed > 0)

        // Scrolled to the middle of the second hunk.
        let layout = try #require(rig.controller.layout)
        rig.scroll(new, toY: new.textView.frame.height * 0.35)
        #expect(try rig.expectPairsLevel("scrolled").all > 5)

        // A collapsed region expanded in place, both sides.
        let region = try #require(layout.regions.first { $0.isCollapsed && $0.old.lowerBound > 0 })
        rig.controller.expandRegion(region.id)
        rig.layOut()
        #expect(rig.controller.layout?.regions.first { $0.id == region.id }?.isCollapsed == false)
        rig.scroll(new, toY: 0)
        #expect(try rig.expectPairsLevel("expanded").all > 5)

        // Comment boxes open on one side and leave room on the other.
        let changed = try #require(layout.pairs.first { $0.isChange })
        rig.controller.setCommentGaps([
            LeoSideBySideLayout.Comment(id: "a", side: .new, line: changed.new + 1, height: 90),
            LeoSideBySideLayout.Comment(id: "b", side: .old, line: changed.old, height: 60),
        ])
        rig.layOut()
        let withComments = try rig.expectPairsLevel("comments")
        #expect(withComments.all > 3 && withComments.changed > 0)

        // At the very bottom both sides end level.
        rig.scroll(new, toY: new.textView.frame.height)
        #expect(try rig.expectPairsLevel("bottom").all > 3)
        #expect(abs(rig.controller.oldSide!.textView.frame.height - new.textView.frame.height) <= Self.tolerance)
    }

    @Test func scrollSynced() async throws {
        var oldLines = LeoDiffFixtures.oldLines
        oldLines[0] += String(repeating: " wide", count: 80)
        var newLines = LeoDiffFixtures.newLines
        newLines[0] += String(repeating: " wide", count: 80)
        let rig = LeoDiffViewRig()
        defer { Task { await rig.close() } }
        rig.controller.collapsesUnchanged = false
        rig.controller.show(LeoDiffFixtures.content(old: LeoDiffFixtures.text(oldLines), new: LeoDiffFixtures.text(newLines)))
        rig.layOut()
        let old = try #require(rig.controller.oldSide)
        let new = try #require(rig.controller.newSide)

        // The other side follows, on both axes, with its lines level.
        rig.scroll(new, toY: 600, x: 120)
        #expect(old.scrollView.contentView.bounds.origin == NSPoint(x: 120, y: 600))
        #expect(try rig.expectPairsLevel("new scrolled").all > 5)

        rig.scroll(old, toY: 250, x: 40)
        #expect(new.scrollView.contentView.bounds.origin == NSPoint(x: 40, y: 250))
        #expect(try rig.expectPairsLevel("old scrolled").all > 5)
    }

    // MARK: - Sides

    @Test func oldSideReadOnly() async throws {
        let rig = LeoDiffViewRig()
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let old = try #require(rig.controller.oldSide)
        #expect(!old.textView.isEditable)

        // Something to undo already, in a closed group of its own: anything
        // the attempts below register opens a newer group on top (and undo
        // closes that group first).
        let undo = try #require(old.textView.undoManager)
        let marker = LeoUndoMarker()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        undo.registerUndo(withTarget: marker) { $0.undone += 1 }
        undo.endUndoGrouping()
        undo.groupsByEvent = true

        // Pasting, dropping and typing onto it change nothing.
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("leo-diff-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("pasted\n", forType: .string)
        old.textView.setSelectedRange(NSRange(location: 0, length: 0))
        _ = old.textView.readSelection(from: pasteboard)
        let dropPoint = old.textView.convert(NSPoint(x: 40, y: 40), to: nil)
        _ = old.textView.performDragOperation(
            LeoDockDraggingInfo(pasteboard: pasteboard, source: nil, window: old.textView.window, location: dropPoint))
        old.textView.insertText("typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(old.buffer.text == LeoDiffFixtures.old)

        // And added nothing to undo: one undo reaches the action pushed first.
        undo.undo()
        #expect(marker.undone == 1, "the first undo undid the action pushed before the attempts")
        #expect(!undo.canUndo, "the attempts registered nothing")
        #expect(old.buffer.text == LeoDiffFixtures.old)
    }

    @Test func newSideIsTheRowDocumentBuffer() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-diff-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try LeoDiffFixtures.new.write(to: directory.appendingPathComponent("Sources/Value.swift"), atomically: true, encoding: .utf8)
        let root = directory.path
        let file = LeoDiffFixtures.file()
        let source = LeoFakeChangesSource {
            $0.root = root
            $0.lists[.allChanges] = LeoChangesFixtures.set([file])
            $0.loaded[file.path] = file
        }
        let store = LeoEditorDocumentStore()
        let fileID = LeoEditorFileID(host: .local, path: root + "/Sources/Value.swift")
        let open: LeoEditorDocumentStore.Open = { try await LeoEditorDocument.open(fileID, access: LeoFileAccessor.local(), policy: .default) }
        // An editor tab already shows the file.
        let document = try await store.acquire(fileID, open: open)
        let (_, tabView) = document.buffer.makeViewStack()
        let rig = LeoDiffViewRig(source: source, documents: .store(store, makeAccess: { _ in LeoFileAccessor.local() }))
        defer { Task { await rig.close() } }
        await rig.changes.model.open()
        await rig.controller.load(path: file.path)

        let new = try #require(rig.controller.newSide)
        #expect(new.buffer === document.buffer)
        #expect(store.referenceCount(of: document) == 2)
        #expect(new.textView.viewStack !== tabView.viewStack)
        #expect(document.buffer.viewStacks.contains { $0 === new.textView.viewStack })
        #expect(rig.controller.oldSide?.buffer.text == LeoDiffFixtures.old)

        await rig.controller.close()
        #expect(store.referenceCount(of: document) == 1)
        await store.release(document)
    }

    // MARK: - Navigation

    @Test func prevNextHunk() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 260))
        defer { Task { await rig.close() } }
        rig.controller.collapsesUnchanged = false
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let layout = try #require(rig.controller.layout)
        let new = try #require(rig.controller.newSide)
        let header = LeoDiffViewController.Metrics.standard.headerHeight

        /// The hunk's header sits at the top: its first line is one header below it.
        func expectAtTop(_ hunk: Int) throws {
            rig.layOut()
            let offset = try #require(rig.offsetFromTop(new, line: layout.hunkAnchors[hunk].new))
            #expect(abs(offset - header) <= Self.tolerance, "hunk \(hunk) at \(offset)")
            #expect(rig.controller.hunkHeaderView(at: hunk)?.isHidden == false)
        }

        rig.controller.showNextHunk()
        try expectAtTop(0)
        rig.controller.showNextHunk()
        try expectAtTop(1)
        rig.controller.showNextHunk()
        try expectAtTop(2)
        rig.controller.showPreviousHunk()
        try expectAtTop(1)
    }

    @Test func blameFetchedOnlyWhenHeaderVisible() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 240))
        defer { Task { await rig.close() } }
        rig.controller.collapsesUnchanged = false
        // HEAD has every edit: each hunk is committed.
        rig.controller.show(LeoDiffFixtures.content(headText: LeoDiffFixtures.new))
        rig.layOut()
        await rig.controller.settle()
        let layout = try #require(rig.controller.layout)
        #expect(layout.hunkAnchors.count >= 4)

        // Only the first header is on screen.
        #expect(rig.texts.blameCalls.count == 1)
        #expect(rig.controller.hunkHeaderView(at: 0)?.originText == "Committed · abc1234")
        #expect(rig.controller.hunkHeaderView(at: 2)?.originText == nil)

        // Straight to the third hunk: the second is never on screen.
        rig.controller.showHunk(2)
        rig.layOut()
        await rig.controller.settle()
        #expect(try #require(rig.controller.hunkHeaderView(at: 1)).isHidden)
        #expect(rig.texts.blameCalls.count == 2)
        #expect(rig.controller.hunkHeaderView(at: 2)?.originText == "Committed · abc1234")

        // Scrolling back and forth asks nothing again.
        let new = try #require(rig.controller.newSide)
        rig.scroll(new, toY: 0)
        rig.controller.showHunk(2)
        rig.layOut()
        await rig.controller.settle()
        #expect(rig.texts.blameCalls.count == 2)
    }
}

/// An undoable action that only counts its undos.
final class LeoUndoMarker {
    var undone = 0
}
