import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Folding in an editor tab (engine M2, plan step 4): a fold hides its lines
/// inline, behind a pill on its header row (mockup 02), without touching the
/// text, its undo, or any other view.
@MainActor
struct LeoFoldControllerTests {
    private typealias Rig = LeoFoldTestRig

    @Test func foldDrawsNoHiddenRowsAndPillOnHeader() async throws {
        let rig = Rig()
        defer { rig.close() }

        await rig.controller.fold(at: 3)
        rig.view.layOut()

        #expect(rig.isFolded(2))
        #expect(rig.hiddenLines == [3..<5])
        #expect(rig.hiddenLinesDrawn.isEmpty)
        let header = try #require(rig.view.fragment(ofLine: 2) as? LeoFoldPillFragment)
        #expect(header.presentation.pill == "··· 1 line")
        #expect(header.presentation.closingText == "}")
        // The row after the header is the line after the fold, right below it.
        let next = try #require(rig.view.fragment(ofLine: 5))
        #expect(abs(next.layoutFragmentFrame.minY - header.layoutFragmentFrame.maxY) <= 0.5)
        // The pill sits on the header's row, after the header's own last character.
        let lastCharacter = try #require(Self.segmentFrame(of: NSRange(location: rig.end(ofLine: 2) - 1, length: 1), in: rig))
        let pill = header.pillRect.offsetBy(dx: header.layoutFragmentFrame.minX, dy: header.layoutFragmentFrame.minY)
        #expect(pill.minX >= lastCharacter.maxX)
        #expect(pill.midY > lastCharacter.minY && pill.midY < lastCharacter.maxY)
        #expect(header.renderingSurfaceBounds.contains(header.pillRect))
    }

    @Test func pillClickUnfolds() async throws {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 3)
        rig.view.layOut()
        let header = try #require(rig.view.fragment(ofLine: 2) as? LeoFoldPillFragment)
        let origin = rig.textView.textContainerOrigin
        let pill = header.pillRect.offsetBy(dx: header.layoutFragmentFrame.minX + origin.x, dy: header.layoutFragmentFrame.minY + origin.y)
        let point = rig.textView.convert(NSPoint(x: pill.midX, y: pill.midY), to: nil)

        Self.click(at: point, in: rig)

        #expect(!rig.isFolded(2))
        #expect(rig.hiddenLines.isEmpty)
        #expect(!(rig.view.fragment(ofLine: 2) is LeoFoldPillFragment))
    }

    @Test func downFromHeaderLandsOnLineAfterFold() async {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 5)
        rig.view.layOut()
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 5) + 4, length: 0))

        rig.textView.moveDown(nil)

        #expect(rig.view.caretLine() == 10)
        #expect(rig.isFolded(5))
    }

    /// → at the header's end jumps over the fold to the line after it, and ←
    /// from there comes back to the header's end; the fold stays shut.
    @Test func rightArrowAtHeaderEndSnapsPastFoldKeepsIt() async {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 5)
        rig.view.layOut()
        rig.textView.setSelectedRange(NSRange(location: rig.end(ofLine: 5), length: 0))

        rig.textView.moveRight(nil)
        #expect(rig.textView.selectedRange() == NSRange(location: rig.start(ofLine: 10), length: 0))
        #expect(rig.isFolded(5))

        rig.textView.moveLeft(nil)
        #expect(rig.textView.selectedRange() == NSRange(location: rig.end(ofLine: 5), length: 0))
        #expect(rig.isFolded(5))
        #expect(rig.hiddenLines == [6..<10])
    }

    @Test func typingAtHeaderEndKeepsFold() async {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 2)
        rig.view.layOut()
        rig.textView.setSelectedRange(NSRange(location: rig.end(ofLine: 2), length: 0))

        rig.textView.insertText(" // x", replacementRange: NSRange(location: NSNotFound, length: 0))
        rig.view.layOut()

        #expect(rig.text(ofLine: 2) == "    init(id: Int) { // x")
        #expect(rig.isFolded(2))
        #expect(rig.view.hiddenText == ["        self.id = id\n    }\n"])
        #expect(rig.view.fragment(ofLine: 2) is LeoFoldPillFragment)
        #expect(rig.hiddenLinesDrawn.isEmpty)
    }

    @Test func forwardDeleteAtHeaderEndUnfolds() async {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 2)
        #expect(rig.hiddenLines == [3..<5])
        let headerEnd = rig.end(ofLine: 2)
        rig.textView.setSelectedRange(NSRange(location: headerEnd, length: 0))

        rig.textView.deleteForward(nil)

        #expect(rig.buffer.text == (Rig.text as NSString).replacingCharacters(in: NSRange(location: headerEnd, length: 1), with: ""))
        #expect(!rig.isFolded(2))
        #expect(rig.hiddenLines.isEmpty)
    }

    /// A find match inside folds opens the folds holding it, and only those:
    /// `init`, folded inside the same `struct`, stays folded.
    @Test func findMatchInsideFoldUnfolds() async {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 2)
        await rig.controller.fold(at: 5)
        await rig.controller.fold(at: 1)
        #expect(rig.hiddenLines == [2..<12])
        let bar = LeoFindBar(textView: rig.textView)
        bar.queryField.stringValue = "two()"
        bar.refresh()
        await bar.settled()

        bar.findNext()

        let match = NSRange(location: rig.start(ofLine: 7) + 8, length: 5)
        #expect(rig.textView.selectedRange() == match)
        #expect(!rig.isFolded(1) && !rig.isFolded(5))
        #expect(rig.isFolded(2))
        #expect(rig.hiddenLines == [3..<5])
    }

    /// Go to line (a jump bar symbol, a link) into folded text opens it.
    @Test func goToLineInsideFoldUnfolds() async {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 5)
        #expect(rig.hiddenLines == [6..<10])

        rig.textView.reveal(line: 8, column: 9)

        #expect(!rig.isFolded(5))
        #expect(rig.hiddenLines.isEmpty)
        #expect(rig.textView.selectedRange() == NSRange(location: rig.start(ofLine: 7) + 8, length: 0))
    }

    @Test func foldUnfoldNeverEnterUndoAndStorageIdentical() async throws {
        let rig = Rig()
        defer { rig.close() }
        let before = try #require((rig.buffer.textStorage.string as NSString).copy() as? String)
        let edits = rig.stack.characterEdits

        await rig.controller.fold(at: 2)
        await rig.controller.fold(at: 1)
        #expect(rig.hiddenLines == [2..<12])
        rig.controller.unfold(at: 1)
        await rig.controller.foldAll()
        #expect(rig.hiddenLines == [2..<12])
        rig.controller.unfoldAll()

        #expect(!rig.buffer.undoManager.canUndo)
        #expect(rig.buffer.textStorage.string == before)
        #expect(rig.stack.characterEdits == edits)
    }

    /// Unfolding the outer fold shows the inner one still folded.
    @Test func unfoldingOuterKeepsInnerFolded() async {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 3)
        await rig.controller.fold(at: 1)
        #expect(rig.hiddenLines == [2..<12])

        rig.controller.unfold(at: 1)
        rig.view.layOut()

        #expect(rig.hiddenLines == [3..<5])
        #expect(rig.view.fragment(ofLine: 2) is LeoFoldPillFragment)
        #expect(!(rig.view.fragment(ofLine: 1) is LeoFoldPillFragment))
    }

    @Test func foldInGroupACausesNoProcessEditingInB() async throws {
        let buffer = LeoEditorBuffer(text: Rig.text)
        let a = Rig(buffer, ranges: Rig.ranges)
        let b = LeoProjectionTestRig(buffer)
        defer { a.close(); b.close() }
        let storage = try #require(b.stack.contentStorage as? LeoEditorContentStorage)
        let calls = storage.processEditingCalls

        await a.controller.fold(at: 5)
        #expect(a.hiddenLines == [6..<10])
        a.controller.unfold(at: 5)
        await a.controller.foldAll()

        #expect(storage.processEditingCalls == calls)
        #expect(b.stack.projection.isIdentity)
    }

    /// Fold All from mid-file keeps the line at the top (or the header now
    /// standing for it) in place, and Unfold All keeps the header there.
    @Test func foldAllMidFileKeepsTopLine() async throws {
        let (text, ranges) = Rig.blocks(400)
        let rig = Rig(LeoEditorBuffer(text: text), ranges: ranges)
        defer { rig.close() }
        rig.view.scroll(toY: try #require(rig.view.textTop(ofLine: 1002)))
        #expect(rig.view.topVisibleLine == 1002)

        await rig.controller.foldAll()
        rig.view.layOut()
        #expect(rig.view.topVisibleLine == 1000)
        #expect(rig.hiddenLinesDrawn.isEmpty)

        rig.controller.unfoldAll()
        rig.view.layOut()
        #expect(rig.view.topVisibleLine == 1000)
    }

    @Test func everyRefreshInsideTransaction() async throws {
        let rig = Rig()
        defer { rig.close() }
        let storage = try #require(rig.stack.contentStorage as? LeoEditorContentStorage)

        await rig.controller.fold(at: 2)
        rig.view.layOut()
        #expect(rig.hiddenLines == [3..<5])
        rig.controller.unfold(at: 2)
        await rig.controller.foldAll()
        rig.view.layOut()
        rig.controller.unfoldAll()
        rig.view.layOut()

        #expect(storage.attributePassesOutsideTransaction == 0)
    }

    @Test func foldWaitsForMarkedTextThenLands() async {
        let rig = Rig()
        defer { rig.close() }
        rig.textView.setSelectedRange(NSRange(location: rig.buffer.lineIndex.length, length: 0))
        rig.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))

        await rig.controller.fold(at: 5)
        #expect(rig.isFolded(5))
        #expect(rig.hiddenLines.isEmpty, "a fold waits for the composition")

        rig.textView.insertText("日", replacementRange: NSRange(location: NSNotFound, length: 0))
        rig.view.layOut()

        #expect(rig.text(ofLine: 12) == "let b = 1日")
        #expect(rig.isFolded(5))
        #expect(rig.hiddenLines == [6..<10])
        #expect(rig.hiddenLinesDrawn.isEmpty)
    }

    /// VoiceOver reads the header row as its text and the lines it holds,
    /// skips the hidden lines, and has the pill as a button that unfolds.
    @Test func headerRowAccessibilityReadsLinesFolded() async throws {
        let rig = Rig()
        defer { rig.close() }
        await rig.controller.fold(at: 5)
        rig.view.layOut()
        let textView = rig.textView

        let headerLine = textView.accessibilityLine(for: rig.start(ofLine: 5))
        let header = textView.accessibilityRange(forLine: headerLine)
        #expect(textView.accessibilityString(for: header) == "func f() {, 3 lines folded")
        let next = textView.accessibilityRange(forLine: headerLine + 1)
        #expect(next.location == rig.start(ofLine: 10))

        let pill = try #require(textView.accessibilityChildren()?.compactMap { $0 as? LeoPillAccessibilityElement }.first)
        #expect(pill.accessibilityLabel() == "Unfold 3 lines")
        #expect(pill.accessibilityPerformPress())
        #expect(!rig.isFolded(5))
        #expect(rig.hiddenLines.isEmpty)
    }

    @Test func textLayoutManagerSurvivesFold() async {
        let rig = Rig()
        defer { rig.close() }

        await rig.controller.foldAll()
        rig.view.layOut()
        #expect(rig.hiddenLines == [2..<12])
        #expect(rig.textView.isTextKit2)
        rig.controller.unfoldAll()
        rig.view.layOut()
        #expect(rig.textView.isTextKit2)
    }

    // MARK: - Helpers

    /// The frame TextKit gives `range`'s text, in the container's coordinates.
    private static func segmentFrame(of range: NSRange, in rig: Rig) -> CGRect? {
        guard let layoutManager = rig.textView.textLayoutManager, let content = layoutManager.textContentManager,
              let start = content.location(layoutManager.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end) else { return nil }
        var frame: CGRect?
        layoutManager.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, segment, _, _ in
            frame = segment
            return false
        }
        return frame
    }

    /// A click at `point` (window coordinates) through the view's own `mouseDown`.
    /// The release is queued first, so a click the view tracks itself ends.
    private static func click(at point: NSPoint, in rig: Rig) {
        let window = rig.view.window
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
        }
        if let up = event(.leftMouseUp) { window.postEvent(up, atStart: false) }
        if let down = event(.leftMouseDown) { rig.textView.mouseDown(with: down) }
        window.discardEvents(matching: .leftMouseUp, before: nil)
    }
}
