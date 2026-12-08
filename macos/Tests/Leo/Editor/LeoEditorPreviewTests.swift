import AppKit
import Combine
import Foundation
import LeoSyntax
import Testing

@testable import Ghostty
@testable import LeoKit

/// Previewing in the editor (plan decisions 6 and 12): a line is scrolled
/// into view and banded without moving the caret, the scroll it started
/// from comes back exactly, and the replace preview strikes matches without
/// editing the text or invalidating its layout.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoEditorPreviewTests {
    private typealias Rig = LeoProjectionTestRig
    /// Layout positions are sums of whole-point line heights in floats.
    private static let tolerance: CGFloat = 1

    private func makeRig(lines: Int = 300) -> Rig {
        Rig(LeoEditorBuffer(text: Rig.numbered(lines)))
    }

    /// `line`'s laid-out fragment frame, in the text view.
    private func frame(ofLine line: Int, in rig: Rig) throws -> NSRect {
        let fragment = try #require(rig.fragment(ofLine: line))
        return fragment.layoutFragmentFrame.offsetBy(dx: 0, dy: rig.textView.textContainerOrigin.y)
    }

    /// The ranges the strike overlay paints over this view's text.
    private func renderedStrikes(_ rig: Rig) -> [NSRange] {
        rig.textView.decorations.strikeBoxes().map(\.range).reduce(into: []) { ranges, range in
            if ranges.last != range { ranges.append(range) }
        }
    }

    // MARK: - Preview

    @Test func previewScrollsWithoutMovingCaret() throws {
        let rig = makeRig()
        defer { rig.close() }
        let selection = NSRange(location: rig.start(ofLine: 3) + 2, length: 3)
        rig.textView.setSelectedRange(selection)
        rig.layOut()

        rig.textView.preview(line: 201)
        rig.layOut()

        let target = try frame(ofLine: 200, in: rig)
        #expect(rig.textView.visibleRect.contains(target), "the previewed line is wholly in view")
        #expect(rig.textView.selectedRange() == selection, "the caret and selection never move")
    }

    @Test func previewOfALineInViewKeepsTheScroll() {
        let rig = makeRig()
        defer { rig.close() }
        let origin = rig.scrollView.contentView.bounds.origin

        rig.textView.preview(line: 4)
        rig.layOut()

        #expect(rig.scrollView.contentView.bounds.origin == origin)
        #expect(rig.textView.previewBand.bandLines == [3..<4])
    }

    @Test func restoreReturnsExactScrollOrigin() throws {
        let rig = makeRig()
        defer { rig.close() }
        // Part way into line 40, so a whole-line approximation would show.
        rig.scroll(toY: try frame(ofLine: 40, in: rig).minY + 5)
        let before = rig.textView.scrollPosition
        let origin = rig.scrollView.contentView.bounds.origin
        let top = rig.topVisibleLine
        #expect(before.origin == origin)

        rig.textView.preview(line: 281)
        rig.layOut()
        #expect(rig.topVisibleLine != top)
        rig.textView.restore(before)
        rig.layOut()

        #expect(rig.scrollView.contentView.bounds.origin == origin)
        #expect(rig.topVisibleLine == top)
        #expect(rig.textView.scrollPosition == before)
    }

    @Test func previewBandIsOnTargetLineRect() throws {
        let rig = makeRig()
        defer { rig.close() }

        rig.textView.preview(line: 151)
        rig.layOut()

        let band = rig.textView.previewBand
        #expect(band.bandLines == [150..<151])
        #expect(band.opacity == 1)
        let shown = try #require(band.bandFrames.first)
        let line = try frame(ofLine: 150, in: rig)
        #expect(abs(shown.minY - line.minY) <= Self.tolerance)
        #expect(abs(shown.maxY - line.maxY) <= Self.tolerance)
        #expect(shown.width >= rig.textView.bounds.width - Self.tolerance)

        // Scrolled by hand, the band stays on its line.
        rig.scroll(toY: rig.scrollView.contentView.bounds.minY - line.height * 3)
        let moved = try #require(band.bandFrames.first)
        #expect(abs(moved.minY - (try frame(ofLine: 150, in: rig)).minY) <= Self.tolerance)

        rig.textView.clearPreview()
        #expect(band.bandLines.isEmpty)
        #expect(band.bandFrames.isEmpty)
    }

    /// A preview band holds until cleared: it never starts the reload fade.
    @Test func nonFadingBandHoldsOnTheClock() {
        let rig = makeRig(lines: 10)
        defer { rig.close() }
        let clock = LeoManualClock()
        let overlay = LeoReloadHighlightOverlay(clock: clock.reloadClock)
        overlay.install(in: rig.textView)

        overlay.show([2..<3], fades: false)
        clock.advance(by: LeoReloadHighlightOverlay.duration * 2)

        #expect(!overlay.isFading)
        #expect(overlay.opacity == 1)
        #expect(overlay.bandLines == [2..<3])
        overlay.show([4..<5])
        #expect(overlay.isFading, "a reload band still fades")
    }

    // MARK: - Decorations

    @Test func decorationsNeverEditStorage() throws {
        let rig = makeRig(lines: 20)
        defer { rig.close() }
        let storage = try #require(rig.stack.contentStorage as? LeoEditorContentStorage)
        let passes = storage.processEditingCalls
        let fragment = try #require(rig.fragment(ofLine: 2))
        let text = rig.buffer.textStorage.string
        let ranges = [NSRange(location: rig.start(ofLine: 2) + 1, length: 2), NSRange(location: rig.start(ofLine: 5), length: 4)]

        rig.textView.decorations.strike(ranges)
        rig.layOut()

        #expect(rig.textView.decorations.struckRanges == ranges)
        #expect(renderedStrikes(rig) == ranges)
        #expect(storage.processEditingCalls == passes, "no storage pass at all")
        #expect(rig.buffer.textStorage.string == text)
        var storedStrike = false
        rig.buffer.textStorage.enumerateAttribute(.strikethroughStyle, in: NSRange(location: 0, length: rig.buffer.textStorage.length)) { value, _, _ in
            if value != nil { storedStrike = true }
        }
        #expect(!storedStrike, "the strike lives in an overlay, not the text")
        #expect(rig.fragment(ofLine: 2) === fragment, "the line's layout is kept, only redrawn")
        #expect(!rig.buffer.undoManager.canUndo)

        rig.textView.decorations.clear()
        #expect(rig.textView.decorations.struckRanges.isEmpty)
        #expect(renderedStrikes(rig).isEmpty)
        #expect(storage.processEditingCalls == passes)
    }

    /// Step 9b opens a file and strikes at once, so the syntax pass lands
    /// after: re-vending the coloured paragraphs must keep the strikes.
    @Test func strikesSurviveTheSyntaxRecolour() async throws {
        let source = (0..<20).map { "let value\($0) = \"text\" // note \($0)" }.joined(separator: "\n")
        let rig = Rig(LeoEditorBuffer(text: source))
        defer { rig.close() }
        let ranges = [NSRange(location: rig.start(ofLine: 2) + 4, length: 6), NSRange(location: rig.start(ofLine: 7) + 4, length: 6)]
        rig.textView.decorations.strike(ranges)
        rig.layOut()
        #expect(renderedStrikes(rig) == ranges)

        rig.textView.language = .swift
        rig.textView.fileExtension = "swift"
        rig.textView.highlighting.reload(language: .swift, fileExtension: "swift")
        await rig.textView.highlighting.settled()
        rig.layOut()

        try #require(!rig.textView.syntaxDecorator.spans.all.isEmpty, "the recolour ran")
        #expect(rig.textView.decorations.struckRanges == ranges)
        #expect(renderedStrikes(rig) == ranges)
    }

    /// Like the find bar's matches, the strikes are boxes over the text from its segments: a
    /// tint over each struck part with a line through it, on the part's own line.
    @Test func strikesAreBoxesWithALineThroughTheirText() throws {
        let rig = makeRig(lines: 20)
        defer { rig.close() }
        let range = NSRange(location: rig.start(ofLine: 5) + 1, length: 3)

        rig.textView.decorations.strike([range])
        rig.layOut()

        let boxes = rig.textView.decorations.strikeBoxes()
        try #require(boxes.count == 1)
        let box = boxes[0]
        let line = try frame(ofLine: 5, in: rig)
        #expect(box.range == range)
        #expect(box.rect.minY >= line.minY - Self.tolerance && box.rect.maxY <= line.maxY + Self.tolerance, "on its own line")
        #expect(box.rect.width > 0 && box.rect.minX > line.minX, "the struck characters, not the line's start")
        #expect(box.line.minX == box.rect.minX && box.line.maxX == box.rect.maxX, "the line runs the box's width")
        #expect(box.line.minY > box.rect.minY && box.line.maxY < box.rect.maxY, "through the text, inside the box")

        rig.textView.decorations.clear()
        #expect(rig.textView.decorations.strikeBoxes().isEmpty)
    }

    @Test func onlyStrikesInViewAreBoxed() {
        let rig = makeRig()
        defer { rig.close() }
        let near = NSRange(location: rig.start(ofLine: 2), length: 4)
        let far = NSRange(location: rig.start(ofLine: 290), length: 4)

        rig.textView.decorations.strike([near, far])
        rig.layOut()

        #expect(renderedStrikes(rig) == [near])
    }

    @Test func decorationsClearOnUserEdit() async throws {
        let rig = makeRig(lines: 20)
        defer { rig.close() }
        rig.textView.decorations.strike([NSRange(location: rig.start(ofLine: 6), length: 4)])
        rig.layOut()
        #expect(!renderedStrikes(rig).isEmpty)

        rig.textView.setSelectedRange(NSRange(location: 0, length: 0))
        rig.textView.insertText("x", replacementRange: rig.textView.selectedRange())

        #expect(rig.textView.decorations.struckRanges.isEmpty, "the planned ranges no longer fit the text")
        await leoWaitUntil { renderedStrikes(rig).isEmpty }
        #expect(renderedStrikes(rig).isEmpty)
    }

    // MARK: - Through the pane model

    @Test func paneModelPreviewsAndEscRestores() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() })
            let pane = LeoEditorPaneViewController(model: model)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = pane.view
            defer { window.contentView = nil }
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", Rig.numbered(300))))
            let textView = pane.textView
            await leoWaitUntil { textView.string.utf16.count > 0 }
            window.layoutIfNeeded()
            let start = textView.scrollPosition
            let selection = textView.selectedRange()

            model.preview(line: 250)
            model.preview(line: 260)
            await leoWaitUntil { textView.previewBand.bandLines == [259..<260] }
            #expect(textView.previewBand.bandLines == [259..<260])
            #expect(textView.scrollPosition != start)
            #expect(textView.selectedRange() == selection)

            model.endPreview(restoringScroll: true)
            await leoWaitUntil { textView.previewBand.bandLines.isEmpty }
            #expect(textView.previewBand.bandLines.isEmpty)
            #expect(textView.scrollPosition == start, "Esc goes back to where the first preview began")

            let match = NSRange(location: 7, length: 1)
            model.strikePreview([match])
            await leoWaitUntil { textView.decorations.struckRanges == [match] }
            #expect(textView.decorations.struckRanges == [match])
            model.strikePreview([])
            await leoWaitUntil { textView.decorations.struckRanges.isEmpty }
            #expect(textView.decorations.struckRanges.isEmpty)
        }
    }
}
