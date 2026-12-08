import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The resolve view (06c, plan step 9): the agent's version and yours side
/// by side over the editable Result, aligned chunk by chunk and scrolled
/// together; arrows pick a side as one undoable edit; Save Merge writes the
/// Result exactly; Cancel leaves everything as it was.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoMergeViewControllerTests {
    private typealias Fixtures = LeoMergeFixtures

    private func withConflict(
        _ body: (LeoFileSandbox, LeoEditorDocument) async throws -> Void
    ) async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let document = try await LeoMergeConflict.open(sandbox, access: access)
            try await body(sandbox, document)
        }
    }

    /// Types `text` at the start of another view of `document`'s buffer, as
    /// typing in a second pane showing the file does.
    private func typeInAnotherPane(_ text: String, into document: LeoEditorDocument) {
        let (scrollView, textView) = document.buffer.makeViewStack()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        defer {
            window.contentView = nil
            window.close()
        }
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func conflictID(_ controller: LeoMergeViewController) throws -> LeoMergeResult.ConflictID {
        try #require(controller.session?.conflicts.first)
    }

    /// The session's state an arrow and its undo must put back together.
    private struct ChunkState: Equatable {
        let text: String
        let resolutions: [LeoMergeResult.ConflictID: LeoMergeSession.Resolution]
        let extents: [LeoMergeLayout.Extent]
        let labels: [String?]
        let canSave: Bool
    }

    private func state(_ controller: LeoMergeViewController) throws -> ChunkState {
        let session = try #require(controller.session)
        #expect(controller.resultBuffer.text == session.text, "the Result shows the session's text")
        return ChunkState(
            text: controller.resultBuffer.text, resolutions: session.resolutions, extents: session.extents,
            labels: session.chunks.indices.map(session.label(forChunk:)), canSave: controller.saveMergeButton.isEnabled)
    }

    // MARK: - Layout and scrolling

    /// The invariant: after any scroll -- a long jump from either top pane
    /// or the Result -- each chunk starts at the same height in every pane.
    @Test func chunkStartsShareYAcrossThreePanesAfterScroll() async throws {
        try await withConflict { _, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let agent = try #require(rig.controller.agentPane)
            let result = try #require(rig.controller.resultPane)
            let yours = try #require(rig.controller.yoursPane)
            let opened = try rig.expectChunkStartsLevel("opened")
            #expect(opened >= 2, "opened on the conflict: \(rig.paneState)")
            // Each pane brings a chunk start a third of the way down; the
            // chunk around it starts level in the other two.
            let session = try #require(rig.controller.session)
            let conflict = try #require(session.focusedConflictChunk)
            let yoursOnly = try #require(session.chunks.firstIndex { if case .mine = $0.kind { true } else { false } })
            let last = session.extents.count - 1
            let stops: [(LeoDiffSide, Int, String)] = [
                (result, session.extents[yoursOnly].result.lowerBound, "result at yours"),
                (yours, session.extents[last].mine.lowerBound, "yours at the end"),
                (agent, session.extents[conflict].theirs.lowerBound, "agent at the conflict"),
                (agent, session.extents[yoursOnly].theirs.lowerBound, "agent back at yours"),
            ]
            for (pane, line, name) in stops {
                rig.scroll(pane, showingLine: line)
                let compared = try rig.expectChunkStartsLevel(name)
                #expect(compared >= 2, "\(name): chunk starts on screen; \(rig.paneState)")
            }
        }
    }

    /// A level pass places the arrows and notes, and placing them lays text
    /// out: once nothing scrolls, the passes must stop, not run every turn.
    @Test func levelingSettlesWhenNothingScrolls() async throws {
        try await withConflict { _, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let agent = try #require(rig.controller.agentPane)
            rig.scroll(agent, toY: 100 * agent.lineHeight)
            for _ in 0..<Self.settlingTurns { await rig.idleTurn() }
            let settled = rig.controller.levelPasses
            #expect(settled > 0, "the scroll levelled the panes")
            for _ in 0..<Self.idleTurns { await rig.idleTurn() }
            #expect(rig.controller.levelPasses == settled, "no level passes once nothing scrolls")
        }
    }

    /// Turns a scroll may take to settle, then turns that must add no pass.
    private static let settlingTurns = 4
    private static let idleTurns = 10

    /// Scrolling any one pane scrolls the other two with it.
    @Test func scrollSyncedAcrossThree() async throws {
        try await withConflict { _, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let panes = rig.panes
            try #require(panes.count == 3)
            // Not the same origin: TextKit estimates the heights of text it
            // hasn't laid out differently in each pane. The same rows on screen.
            for (index, pane) in panes.enumerated() {
                let target = CGFloat(40 + 50 * index) * pane.lineHeight
                rig.scroll(pane, toY: target)
                let rows = try rig.expectRowsLevel("pane \(index) to \(target)")
                #expect(rows >= 5, "pane \(index) to \(target): \(rows) rows in all three; \(rig.paneState)")
            }
        }
    }

    @Test func sidesReadOnlyResultEditable() async throws {
        try await withConflict { _, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let agent = try #require(rig.controller.agentPane)
            let yours = try #require(rig.controller.yoursPane)
            let result = try #require(rig.controller.resultPane)
            #expect(!agent.textView.isEditable)
            #expect(!yours.textView.isEditable)
            #expect(result.textView.isEditable)
            #expect(agent.buffer.text == Fixtures.theirs)
            #expect(yours.buffer.text == Fixtures.mine)

            try rig.type("// merged by hand\n", inResultAt: 0)

            #expect(result.buffer.text.hasPrefix("// merged by hand\nlet value1"))
            #expect(rig.controller.session?.text == result.buffer.text)
            #expect(document.text == Fixtures.mine, "the Result is a scratch buffer: yours is untouched")
        }
    }

    // MARK: - Saving

    /// Acceptance 3: both sides' non-conflicting changes are in the Result
    /// without input, and Save Merge writes exactly the Result's text.
    @Test func saveMergeWritesResultTextExactly() async throws {
        try await withConflict { sandbox, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let controller = rig.controller
            let result = try #require(controller.resultPane).buffer
            #expect(result.text.contains("let mineB = 2"), "yours, merged automatically")
            #expect(!result.text.contains("let value61 ="), "the agent's deletion, merged automatically")
            #expect(result.text.contains("let theirsA = 1"), "the agent's insertion, merged automatically")
            #expect(controller.headerText == "Resolve a.txt · 3 changes merged automatically · 1 conflict left")
            #expect(!controller.saveMergeButton.isEnabled, "a conflict is left")

            try #require(controller.arrowButton(for: try conflictID(controller), taking: .theirs)).performClick(nil)
            try rig.type("// reviewed\n", inResultAt: 0)
            #expect(controller.saveMergeButton.isEnabled)
            let expected = result.text

            controller.saveMergeButton.performClick(nil)
            await controller.settle()

            #expect(try sandbox.contents("a.txt") == expected)
            #expect(document.text == expected)
            #expect(!document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(rig.exits == [.merged])
        }
    }

    /// Spec line 83: offline, the view stays usable and Save Merge goes
    /// pending -- the Result becomes yours, unsaved, based on the agent's
    /// version, and nothing is written until the machine is back.
    @Test func disconnectDuringMergeSaveBecomesPending() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let document = try await LeoMergeConflict.open(sandbox, access: access, host: .remote("devbox"))
            let rig = await LeoMergeViewRig(document: document, label: LeoAgentEditLabel(agent: "Rocket", host: .remote("devbox")))
            defer { rig.close() }
            let controller = rig.controller
            document.isHostConnected = { _ in false }
            access.isOffline = true

            try #require(controller.arrowButton(for: try conflictID(controller), taking: .mine)).performClick(nil)
            #expect(controller.saveMergeButton.isEnabled, "the view stays usable offline")
            let expected = controller.resultBuffer.text

            controller.saveMergeButton.performClick(nil)
            await controller.settle()

            #expect(access.writes.isEmpty)
            #expect(try sandbox.contents("a.txt") == Fixtures.theirs)
            #expect(document.isPendingSave)
            #expect(document.text == expected)
            #expect(document.baseText == Fixtures.theirs)
            #expect(rig.exits == [.merged])
        }
    }

    // MARK: - Cancel and Update

    /// Compare… opens the view in the tab; Cancel puts the banner back with
    /// yours, the agent's text and yours' undo exactly as they were.
    @Test func cancelReturnsToBannerBufferUnchanged() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            pane.agentName = { "Rocket" }
            pane.onCompare = { [weak pane] in pane?.showMerge(dependencies: .inline) }
            pane.loadViewIfNeeded()
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", Fixtures.base)))
            let shown = try #require(model.document)
            shown.buffer.replaceUndoably(with: Fixtures.mine, actionName: "Typing", isOwnGroup: true)
            try sandbox.file("a.txt", Fixtures.theirs)
            try #require(await shown.checkDisk() == .conflict)
            let theirs = shown.theirsText
            #expect(pane.shownBanner?.actions.first == .compare)

            pane.perform(.compare)
            let merge = try #require(pane.merge)
            await merge.settle()
            #expect(!merge.view.isHidden)
            try #require(merge.arrowButton(for: try conflictID(merge), taking: .theirs)).performClick(nil)
            merge.cancelButton.performClick(nil)

            #expect(pane.merge == nil)
            #expect(merge.view.superview == nil)
            #expect(pane.shownBanner?.actions == [.compare, .keepMine, .takeAgents])
            #expect(shown.text == Fixtures.mine)
            #expect(shown.theirsText == theirs)
            #expect(shown.diskState == .changed)
            shown.buffer.undoManager.undo()
            #expect(shown.text == Fixtures.base, "yours' undo is as it was: Undo takes back the typing")
        }
    }

    /// While the merge is being made, typing doesn't reach the tab's text
    /// underneath; once the Result shows, the caret is in it.
    @Test func focusLeavesTheCoveredTextAndLandsInTheResult() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = pane.view
            defer { window.contentView = nil }
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", Fixtures.base)))
            let shown = try #require(model.document)
            shown.buffer.replaceUndoably(with: Fixtures.mine, actionName: "Typing", isOwnGroup: true)
            try sandbox.file("a.txt", Fixtures.theirs)
            try #require(await shown.checkDisk() == .conflict)
            window.makeFirstResponder(pane.textView)
            let (gate, open) = AsyncStream.makeStream(of: Void.self)
            let gated = LeoMergeViewController.Dependencies(
                makeSession: { base, mine, theirs in
                    for await _ in gate { break }
                    return try? LeoMergeSession(base: base, mine: mine, theirs: theirs)
                },
                now: LeoMergeViewController.Dependencies.inline.now)

            pane.showMerge(dependencies: gated)
            let merge = try #require(pane.merge)
            #expect(window.firstResponder !== pane.textView, "keys don't reach the covered text while the merge is made")
            open.yield()
            open.finish()
            await merge.settle()

            let result = try #require(merge.resultPane)
            #expect(window.firstResponder === result.textView)
            merge.cancelButton.performClick(nil)
            await model.release()
        }
    }

    /// 06c: the resolve view takes the tab from the jump bar down, in the
    /// narrowest tab too. The tab's header (its file name) keeps its row
    /// above it, the view's own header band is its first row, nothing in it
    /// pushes the tab wider, and Save Merge stays on screen.
    @Test func resolveViewFitsTheTabBelowItsHeader() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            let narrowest = LeoEditorPaneViewController.minimumWidth
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: narrowest, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = pane.view
            defer { window.contentView = nil }
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", Fixtures.base)))
            let shown = try #require(model.document)
            shown.buffer.replaceUndoably(with: Fixtures.mine, actionName: "Typing", isOwnGroup: true)
            try sandbox.file("a.txt", Fixtures.theirs)
            try #require(await shown.checkDisk() == .conflict)
            window.layoutIfNeeded()
            let header = try #require(pane.view.subviews.first { $0 is LeoEditorHeaderView })
            let headerBefore = header.convert(header.bounds, to: nil)

            pane.showMerge(dependencies: .inline)
            let merge = try #require(pane.merge)
            await merge.settle()
            window.layoutIfNeeded()

            let covered = merge.view.convert(merge.view.bounds, to: nil)
            let headerFrame = header.convert(header.bounds, to: nil)
            #expect(!header.isHidden && headerFrame == headerBefore, "the tab's header keeps its row: \(headerBefore) → \(headerFrame)")
            #expect(merge.view.frame.width == headerBefore.width, "the view spans the tab, no wider: \(merge.view.frame), tab \(headerBefore)")
            let save = merge.saveMergeButton.convert(merge.saveMergeButton.bounds, to: merge.view)
            #expect(!merge.saveMergeButton.isHiddenOrHasHiddenAncestor && merge.view.bounds.contains(save), "Save Merge stays on screen: \(save)")
            #expect(covered.maxY <= headerFrame.minY + 1, "the tab's header shows above: view \(covered), header \(headerFrame)")
            let band = merge.chrome.header.convert(merge.chrome.header.bounds, to: nil)
            #expect(abs(band.maxY - covered.maxY) <= 1, "the header band is the view's first row: band \(band), view \(covered)")
            merge.cancelButton.performClick(nil)
            await model.release()
        }
    }

    /// The view paints only its own frame. AppKit can hand an unclipped
    /// view a dirty rect past its bounds; filled whole, it blanked the tab's
    /// header above the view (06c capture).
    @Test func viewPaintsNothingOutsideItsFrame() async throws {
        try await withConflict { _, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let root = rig.controller.view
            let above: CGFloat = 60
            let size = NSSize(width: root.bounds.width, height: root.bounds.height + above)
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.clear.set()
            NSRect(origin: .zero, size: size).fill(using: .copy)
            root.draw(NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()

            // The bitmap's rows run top down: its first rows are above the view.
            #expect((bitmap.colorAt(x: 10, y: Int(size.height) - 10)?.alphaComponent ?? 0) > 0, "it paints its own frame")
            #expect((bitmap.colorAt(x: 10, y: Int(above / 2))?.alphaComponent ?? 1) == 0, "nothing above it, where the tab's header is")
        }
    }

    /// Compare… in a tab's banner and the capture fixture's `compare` step
    /// (the tab model's request) both open the resolve view.
    @Test func tabsWireCompareAndTheFixtureRequestOpensTheView() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let rowPane = LeoRowPane(makeAccess: { _ in access })
            rowPane.agentName = { "Rocket" }
            let tabs = rowPane.tabs
            let strip = LeoEditorTabsViewController(tabs: tabs, rowPane: rowPane)
            strip.loadViewIfNeeded()
            try await tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", Fixtures.base)))
            let tab = try #require(tabs.selected)
            let pane = strip.view(for: tab)
            pane.loadViewIfNeeded()
            let document = try #require(tab.document)
            document.buffer.replaceUndoably(with: Fixtures.mine, actionName: "Typing", isOwnGroup: true)
            try sandbox.file("a.txt", Fixtures.theirs)
            try #require(await document.checkDisk() == .conflict)
            #expect(pane.onCompare != nil)
            #expect(pane.shownBanner?.actions.first == .compare)

            tab.requestCompare()
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }

            let merge = try #require(pane.merge)
            await merge.settle()
            #expect(merge.session != nil)
            merge.cancelButton.performClick(nil)
            await tabs.release()
        }
    }

    /// The agent wrote again before Save Merge: nothing is written, and the
    /// view says so and offers Update, which re-merges with the newer text.
    @Test func updateShownOnTheirsChangedAgain() async throws {
        try await withConflict { sandbox, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let controller = rig.controller
            try #require(controller.arrowButton(for: try conflictID(controller), taking: .mine)).performClick(nil)
            #expect(controller.changedAgainText == nil)
            let newer = Fixtures.theirs.replacingOccurrences(of: "let value7 = compute(7)", with: "let value7 = again(7) // newer")
            try sandbox.file("a.txt", newer)

            controller.saveMergeButton.performClick(nil)
            await controller.settle()

            #expect(try sandbox.contents("a.txt") == newer, "nothing was written")
            #expect(rig.exits.isEmpty)
            #expect(controller.changedAgainText == "Rocket changed the file again")
            #expect(controller.updateButton.title == "Update · discards your edits in Result")
            #expect(!controller.saveMergeButton.isEnabled, "the Result was merged with the older version")

            controller.updateButton.performClick(nil)
            await controller.settle()

            #expect(controller.changedAgainText == nil)
            #expect(controller.agentPane?.buffer.text == newer)
            #expect(controller.resultBuffer.text.contains("let value7 = again(7) // newer"))
            #expect(controller.session?.unresolvedCount == 1, "Update discards the choices made")
        }
    }

    /// A change found while the view is open (the watcher's check) shows
    /// Update too, before any save is tried.
    @Test func agentWriteWhileOpenShowsUpdate() async throws {
        try await withConflict { sandbox, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            try sandbox.file("a.txt", Fixtures.theirs + "// newer\n")

            #expect(await document.checkDisk() == .conflict)
            await rig.nextTurn()

            #expect(rig.controller.changedAgainText == "Rocket changed the file again")
            #expect(!rig.controller.updateButton.isHidden)
        }
    }

    /// Typing in another pane showing the file: the Result was merged with
    /// yours as it was, so the view says so and Save Merge waits for Update.
    @Test func typingInAnotherPaneMakesTheMergeStale() async throws {
        try await withConflict { sandbox, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let controller = rig.controller
            try #require(controller.arrowButton(for: try conflictID(controller), taking: .theirs)).performClick(nil)
            try #require(controller.saveMergeButton.isEnabled)

            typeInAnotherPane("// typed elsewhere\n", into: document)
            await rig.nextTurn()

            #expect(controller.changedAgainText == "You edited this file in another tab")
            #expect(!controller.chrome.changedAgainRow.isHidden)
            #expect(controller.updateButton.isEnabled)
            #expect(!controller.saveMergeButton.isEnabled, "the Result was merged with yours as it was")
            controller.saveMergeClicked()
            await controller.settle()
            #expect(try sandbox.contents("a.txt") == Fixtures.theirs, "nothing was written")
            #expect(document.text.hasPrefix("// typed elsewhere\n"), "the typing is kept")
            #expect(rig.exits.isEmpty)
        }
    }

    /// Update after typing elsewhere re-merges with yours as it is now: the
    /// Result has the typing, the choices are gone, and Save Merge keeps it.
    @Test func updateRemergesWithYoursEditedInAnotherPane() async throws {
        try await withConflict { sandbox, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let controller = rig.controller
            try #require(controller.arrowButton(for: try conflictID(controller), taking: .theirs)).performClick(nil)
            typeInAnotherPane("// typed elsewhere\n", into: document)
            await rig.nextTurn()

            controller.updateButton.performClick(nil)
            await controller.settle()

            #expect(controller.changedAgainText == nil)
            #expect(controller.yoursPane?.buffer.text == document.text)
            #expect(controller.resultBuffer.text.hasPrefix("// typed elsewhere\n"), "the Result has the typing")
            #expect(controller.session?.unresolvedCount == 1, "Update discards the choices made")
            #expect(!controller.resultBuffer.undoManager.canUndo, "nothing to undo onto text that is gone")

            try #require(controller.arrowButton(for: try conflictID(controller), taking: .theirs)).performClick(nil)
            controller.saveMergeButton.performClick(nil)
            await controller.settle()

            #expect(rig.exits == [.merged])
            let saved = try sandbox.contents("a.txt")
            #expect(saved.hasPrefix("// typed elsewhere\n"), "the typing is in the merge")
            #expect(document.text == saved)
        }
    }

    @Test func updateClearsArrowUndoStack() async throws {
        try await withConflict { sandbox, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let controller = rig.controller
            try #require(controller.arrowButton(for: try conflictID(controller), taking: .theirs)).performClick(nil)
            #expect(controller.resultBuffer.undoManager.canUndo)
            try sandbox.file("a.txt", Fixtures.theirs + "// newer\n")
            #expect(await document.checkDisk() == .conflict)
            await rig.nextTurn()

            controller.updateButton.performClick(nil)
            await controller.settle()

            #expect(!controller.resultBuffer.undoManager.canUndo)
            #expect(!controller.resultBuffer.undoManager.canRedo)
        }
    }

    // MARK: - Arrows

    /// An arrow replaces the conflict's lines in the Result with the side's,
    /// fills that arrow, and is one undoable edit.
    @Test func arrowClickReplacesResultChunkUndoably() async throws {
        try await withConflict { _, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let controller = rig.controller
            let id = try conflictID(controller)
            let before = controller.resultBuffer.text
            let theirsArrow = try #require(controller.arrowButton(for: id, taking: .theirs))
            #expect(!controller.isArrowFilled(for: id, taking: .theirs))

            theirsArrow.performClick(nil)

            #expect(controller.resultBuffer.text == before.replacingOccurrences(
                of: "let value120 = mine(120)\n", with: "let value120 = theirs(120)\nlet theirsExtra = 120\n"))
            #expect(controller.isArrowFilled(for: id, taking: .theirs))
            #expect(!controller.isArrowFilled(for: id, taking: .mine))
            #expect(controller.headerText.hasSuffix("0 conflicts left"))
            #expect(controller.saveMergeButton.isEnabled)

            controller.resultBuffer.undoManager.undo()

            #expect(controller.resultBuffer.text == before)
            #expect(controller.session?.resolutions.isEmpty == true)
            #expect(!controller.isArrowFilled(for: id, taking: .theirs))
            #expect(!controller.saveMergeButton.isEnabled)
            #expect(document.text == Fixtures.mine)
        }
    }

    /// ⌘Z then ⇧⌘Z after an arrow (with typing before it): the text and the
    /// chunks' state come back exactly, each way.
    @Test func arrowUndoThenRedoRoundTripsTextAndChunkState() async throws {
        try await withConflict { _, document in
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let controller = rig.controller
            let initial = try state(controller)
            try rig.type("// first\n", inResultAt: 0)
            let beforeArrow = try state(controller)

            try #require(controller.arrowButton(for: try conflictID(controller), taking: .theirs)).performClick(nil)
            let afterArrow = try state(controller)
            #expect(afterArrow != beforeArrow)

            controller.resultBuffer.undoManager.undo()
            #expect(try state(controller) == beforeArrow)

            controller.resultBuffer.undoManager.redo()
            #expect(try state(controller) == afterArrow)

            controller.resultBuffer.undoManager.undo()
            controller.resultBuffer.undoManager.undo()
            #expect(controller.resultBuffer.text == initial.text, "the typing before the arrow is undone after it")
            #expect(controller.session?.resolutions == initial.resolutions)
        }
    }

    /// An arrow that changes nothing (yours deleted the lines the agent
    /// changed, and the Result already holds the deletion) still ends the
    /// typing before it: typing after it is an undo of its own, and ⌘Z takes
    /// back only that, the text and the session in step.
    @Test func noOpArrowKeepsTheTypingAfterItSeparate() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let document = try await LeoMergeConflict.open(
                sandbox, access: access, base: "a\nb\nc\nd\n", mine: "a\nb\nd\n", theirs: "a\nb\nC, changed\nd\n")
            let rig = await LeoMergeViewRig(document: document)
            defer { rig.close() }
            let controller = rig.controller
            let id = try conflictID(controller)
            let textView = try #require(controller.resultPane?.textView)
            // Each step its own undo group, as AppKit makes one per event: a
            // test's turns aren't events, and typing after a closed group throws.
            let undoManager = controller.resultBuffer.undoManager
            undoManager.groupsByEvent = false
            defer { undoManager.groupsByEvent = true }
            func event(_ step: () throws -> Void) rethrows {
                undoManager.beginUndoGrouping()
                defer { undoManager.endUndoGrouping() }
                try step()
            }
            try event { try rig.type("// a", inResultAt: 0) }
            let typed = controller.resultBuffer.text

            try event { try #require(controller.arrowButton(for: id, taking: .mine)).performClick(nil) }
            #expect(controller.resultBuffer.text == typed, "the Result already held the deletion: the arrow changes nothing")
            #expect(controller.session?.resolutions[id] == .mine)
            let afterArrow = try state(controller)
            event { textView.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0)) }
            #expect(controller.resultBuffer.text.hasPrefix("// ab"))

            try #require(
                undoManager.undoActionName != LeoMergeResultEditor.arrowActionName, "the typing after the arrow is on top of the undo stack")
            undoManager.undo()

            #expect(try state(controller) == afterArrow, "⌘Z takes back the typing only")
            #expect(controller.session?.resolutions[id] == .mine)
        }
    }

    /// Past the diff cap: one whole-file conflict, said as such.
    @Test func tooLargeIsOneWholeFileConflict() async throws {
        try await withConflict { _, document in
            let rig = await LeoMergeViewRig(document: document) { dependencies in
                dependencies.makeSession = { base, mine, theirs in try? LeoMergeSession(base: base, mine: mine, theirs: theirs, maxEditDistance: 1) }
            }
            defer { rig.close() }
            #expect(rig.controller.headerText == "Resolve a.txt · 0 changes merged automatically · 1 conflict left")
            #expect(rig.controller.session?.chunks.count == 1)
        }
    }
}
