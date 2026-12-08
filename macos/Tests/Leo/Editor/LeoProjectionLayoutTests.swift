import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The production projection (hook A, per view): hidden lines are never
/// enumerated, a placeholder row keeps its line's real text, gaps are
/// paragraph spacing above a line that overlay views fill, and applying one
/// never touches the storage, undo, or another view. The projection spike's
/// checks, kept as tests; each reads layout, not pixels.
@MainActor
struct LeoProjectionLayoutTests {
    private typealias Rig = LeoProjectionTestRig

    /// What a placeholder row reads as and draws.
    private static let label = "Show 45 unchanged lines"
    /// Layout positions are whole points here; a little slack for TextKit's
    /// float sums, never a whole line.
    private static let tolerance: CGFloat = 0.5

    private static func hiding(_ lines: Range<Int>) -> LeoTextProjection {
        LeoTextProjection([.hidden(lines: lines, placeholder: label)])
    }

    // MARK: - Hidden lines

    @Test func hiddenLinesAreNeverLaidOut() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(200)))
        defer { rig.close() }

        rig.stack.apply(LeoTextProjection([
            .hidden(lines: 5..<50, placeholder: Self.label),
            .hidden(lines: 52..<54, placeholder: "2 lines"),
        ]))
        rig.layOut()

        let fragments = rig.visibleFragments
        let lines = fragments.map(\.line)
        #expect(lines.prefix(9) == [0, 1, 2, 3, 4, 5, 50, 51, 52])
        #expect(!lines.contains { (6..<50).contains($0) || $0 == 53 })
        // Rows in order, no holes: each next row is the next line, or the
        // line after the hidden range a placeholder stands for.
        for (above, below) in zip(fragments, fragments.dropFirst()) {
            if case .placeholder(let range) = rig.stack.projection.role(ofLine: above.line) {
                #expect(below.line == range.lines.upperBound)
                #expect(above.fragment is LeoPlaceholderFragment)
            } else {
                #expect(below.line == above.line + 1)
                #expect(!(above.fragment is LeoPlaceholderFragment))
            }
        }
    }

    @Test func placeholderKeepsOffsets() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }

        rig.stack.apply(Self.hiding(5..<50))
        rig.layOut()

        let fragment = try #require(rig.fragment(ofLine: 5))
        #expect(fragment is LeoPlaceholderFragment)
        // The row holds line 5's real text (same length), drawn as the label.
        let paragraph = try #require(fragment.textElement as? NSTextParagraph)
        #expect(paragraph.attributedString.string == "line 5\n")
        #expect((fragment as? LeoPlaceholderFragment)?.label == Self.label)
    }

    @Test func caretDownSkipsHiddenLines() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        var entered: [LeoTextProjection.HiddenRange] = []
        // An owner that is told, and keeps the range hidden.
        rig.stack.onRevealHidden = { entered.append($0.hidden) }
        rig.stack.apply(Self.hiding(5..<50))
        rig.layOut()
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 4), length: 0))

        var visited: [Int] = []
        for _ in 0..<3 {
            rig.textView.moveDown(nil)
            visited.append(rig.caretLine())
        }

        #expect(visited == [5, 50, 51])
        #expect(entered.map(\.lines) == [5..<50])
        #expect(rig.stack.projection.hiddenRanges.map(\.lines) == [5..<50])
    }

    /// Decision 3: with no owner, the caret entering a placeholder row expands it.
    @Test func caretEnteringAPlaceholderExpandsIt() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        rig.stack.apply(Self.hiding(5..<50))
        rig.layOut()

        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 5) + 2, length: 0))
        rig.layOut()

        #expect(rig.stack.projection.hiddenRanges.isEmpty)
        #expect(rig.visibleFragments.map(\.line).prefix(8) == [0, 1, 2, 3, 4, 5, 6, 7])
    }

    /// Typing never goes into hidden text: even when the owner keeps the
    /// range hidden, an edit touching it expands it first.
    @Test func typingOnAPlaceholderExpandsItFirst() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        rig.stack.onRevealHidden = { _ in }
        rig.stack.apply(Self.hiding(5..<50))
        rig.layOut()
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 5), length: 0))
        #expect(!rig.stack.projection.hiddenRanges.isEmpty)

        rig.textView.insertText("x", replacementRange: rig.textView.selectedRange())
        rig.layOut()

        #expect(rig.stack.projection.hiddenRanges.isEmpty)
        #expect(rig.textView.string.contains("\nxline 5\nline 6\n"))
        #expect(rig.visibleFragments.map(\.line).contains(6))
    }

    /// Deleting the line break above the first line after a hidden range
    /// would merge it into hidden text: the range expands first.
    @Test func deletingIntoHiddenTextExpandsItFirst() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        rig.stack.onRevealHidden = { _ in }
        rig.stack.apply(Self.hiding(5..<50))
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 50), length: 0))

        rig.textView.deleteBackward(nil)

        #expect(rig.stack.projection.hiddenRanges.isEmpty)
        #expect(rig.textView.string.contains("line 49line 50"))
    }

    // MARK: - Storage and undo

    @Test func applyNeverEntersUndoAndStorageIsIdentical() {
        let text = Rig.numbered(100)
        let buffer = LeoEditorBuffer(text: text)
        buffer.markSaved(text)
        let rig = Rig(buffer)
        defer { rig.close() }
        // A copy, attributes and all: the storage is live (spike Gotcha 5).
        let before = NSAttributedString(attributedString: buffer.textStorage)
        let edits = rig.stack.characterEdits
        var textChanges = 0
        var storagePasses = 0
        let center = NotificationCenter.default
        let observers = [
            center.addObserver(forName: NSText.didChangeNotification, object: rig.textView, queue: nil) { _ in textChanges += 1 },
            center.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: buffer.textStorage, queue: nil) { _ in
                storagePasses += 1
            },
        ]
        defer { observers.forEach(center.removeObserver) }

        rig.stack.apply(LeoTextProjection([
            .hidden(lines: 5..<50, placeholder: Self.label),
            .gap(beforeLine: 60, height: 80, id: "comment"),
        ]), lineStyles: LeoLineStyles([(lines: 55..<58, style: .added)]))
        rig.layOut()
        rig.stack.apply(.identity, lineStyles: LeoLineStyles.none)
        rig.layOut()

        #expect(buffer.textStorage.isEqual(to: before))
        #expect(storagePasses == 0)
        #expect(!buffer.undoManager.canUndo)
        #expect(!buffer.isDirty)
        #expect(rig.stack.characterEdits == edits)
        #expect(textChanges == 0)
    }

    // MARK: - Gaps

    @Test func textBelowGapOffsetByGapHeight() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        let before = try (9...11).map { try #require(rig.textTop(ofLine: $0)) }

        rig.stack.apply(LeoTextProjection([
            .gap(beforeLine: 10, height: 80, id: "header"),
            .gap(beforeLine: 10, height: 40, id: "comment"),
        ]))
        rig.layOut()
        let after = try (9...11).map { try #require(rig.textTop(ofLine: $0)) }

        #expect(abs(after[0] - before[0]) <= Self.tolerance)
        #expect(abs(after[1] - before[1] - 120) <= Self.tolerance)
        #expect(abs(after[2] - before[2] - 120) <= Self.tolerance)
        // The caret on line 10 sits on its text, not in the gap.
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 10), length: 0))
        let caret = try #require(caretRect(in: rig))
        #expect(abs(caret.minY - after[1]) <= Self.tolerance)
    }

    @Test func gapBeforeLineZero() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(20)))
        defer { rig.close() }
        let top = try #require(rig.textTop(ofLine: 0))

        rig.stack.apply(LeoTextProjection([.gap(beforeLine: 0, height: 50, id: "header")]))
        rig.layOut()

        let moved = try #require(rig.textTop(ofLine: 0))
        #expect(abs(moved - top - 50) <= Self.tolerance)
    }

    /// TextKit ignores paragraph spacing on the first paragraph: a gap that an
    /// edit moves onto line 0 (its line joined the first) is the top inset.
    @Test func aGapMovedOntoLineZeroStaysAboveIt() async throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(20)))
        defer { rig.close() }
        let top = try #require(rig.textTop(ofLine: 0))
        rig.stack.apply(LeoTextProjection([.gap(beforeLine: 1, height: 40, id: "header")]))

        let newline = rig.start(ofLine: 1) - 1
        rig.textView.setSelectedRange(NSRange(location: newline, length: 1))
        rig.textView.insertText("", replacementRange: rig.textView.selectedRange())
        await mainQueueTurn()
        rig.layOut()

        #expect(rig.stack.projection.gaps.map(\.line) == [0])
        let moved = try #require(rig.textTop(ofLine: 0))
        #expect(abs(moved - top - 40) <= Self.tolerance)
    }

    /// An edit adding a line at the start of a gap's line keeps exactly one
    /// gap, above the same line number (the edit's own paragraphs are
    /// regenerated; the old one must not keep its spacing).
    @Test func aLineTypedAtAGapsLineKeepsOneGap() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(60)))
        defer { rig.close() }
        rig.stack.apply(LeoTextProjection([.gap(beforeLine: 10, height: 60, id: "header")]))
        rig.layOut()
        let lineHeight = try #require(rig.textTop(ofLine: 12)) - #require(rig.textTop(ofLine: 11))

        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 10), length: 0))
        rig.textView.insertText("new\n", replacementRange: rig.textView.selectedRange())
        rig.layOut()

        #expect(rig.stack.projection.gaps.map(\.line) == [10])
        let tops = try (9...11).map { try #require(rig.textTop(ofLine: $0)) }
        #expect(abs(tops[1] - tops[0] - lineHeight - 60) <= Self.tolerance)
        #expect(abs(tops[2] - tops[1] - lineHeight) <= Self.tolerance)

        // Return at the end of line 9: a new empty line 10 takes no gap, and
        // the gap moves down with "new" to line 11.
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 10) - 1, length: 0))
        rig.textView.insertText("\n", replacementRange: rig.textView.selectedRange())
        rig.layOut()

        #expect(rig.stack.projection.gaps.map(\.line) == [11])
        let moved = try (9...12).map { try #require(rig.textTop(ofLine: $0)) }
        #expect(abs(moved[1] - moved[0] - lineHeight) <= Self.tolerance)
        #expect(abs(moved[2] - moved[1] - lineHeight - 60) <= Self.tolerance)
        #expect(abs(moved[3] - moved[2] - lineHeight) <= Self.tolerance)
    }

    /// Spike check 4: another view's edit moves this view's projection with
    /// the text, and its hidden lines still never lay out.
    @Test func anEditInTheOtherViewKeepsTheProjectionOnItsText() throws {
        let buffer = LeoEditorBuffer(text: Rig.numbered(100))
        let a = Rig(buffer)
        let b = Rig(buffer)
        defer { a.close(); b.close() }
        a.stack.apply(LeoTextProjection([
            .hidden(lines: 10..<20, placeholder: "10 lines"),
            .gap(beforeLine: 30, height: 50, id: "comment"),
        ]))

        b.textView.setSelectedRange(NSRange(location: 0, length: 0))
        b.textView.insertText("a\nb\nc\n", replacementRange: b.textView.selectedRange())
        a.layOut()

        #expect(a.stack.projection == LeoTextProjection([
            .hidden(lines: 13..<23, placeholder: "10 lines"),
            .gap(beforeLine: 33, height: 50, id: "comment"),
        ]))
        let lines = a.visibleFragments.map(\.line)
        #expect(lines.contains(13) && lines.contains(23))
        #expect(!lines.contains { (14..<23).contains($0) })
        let gap = try #require(a.textTop(ofLine: 33)) - #require(a.textTop(ofLine: 32))
        let plain = try #require(a.textTop(ofLine: 32)) - #require(a.textTop(ofLine: 31))
        #expect(abs(gap - plain - 50) <= Self.tolerance)
    }

    // MARK: - Views of one buffer

    @Test func projectionInViewACausesNoProcessEditingInViewB() throws {
        let buffer = LeoEditorBuffer(text: Rig.numbered(200))
        let a = Rig(buffer)
        let b = Rig(buffer)
        defer { a.close(); b.close() }
        let storageB = try #require(b.stack.contentStorage as? LeoEditorContentStorage)
        let callsBefore = storageB.processEditingCalls
        b.stack.decorations.resetVendedParagraphs()

        a.stack.apply(LeoTextProjection([
            .hidden(lines: 5..<50, placeholder: Self.label),
            .gap(beforeLine: 60, height: 80, id: "comment"),
        ]))
        a.layOut()
        b.layOut()

        #expect(storageB.processEditingCalls == callsBefore)
        #expect(b.stack.decorations.vendedParagraphs == 0)
        #expect(b.stack.projection.isIdentity)
        #expect(b.visibleFragments.map(\.line).prefix(8) == [0, 1, 2, 3, 4, 5, 6, 7])
        #expect(a.visibleFragments.map(\.line).prefix(7) == [0, 1, 2, 3, 4, 5, 50])
    }

    // MARK: - Re-anchoring (spike Gotcha 2)

    /// Fold-all from the middle of a big file keeps the top line in view (or
    /// its placeholder, when it is now hidden); so does unfolding.
    @Test func applyReanchorsTopLine() throws {
        let lines = 20_000
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(lines)))
        defer { rig.close() }
        rig.scroll(toY: rig.textView.frame.height / 2)
        let top = try #require(rig.topVisibleLine)
        #expect(top > 1_000)
        let offset = try #require(Self.segmentTop(ofLine: top, in: rig)) - rig.textView.visibleRect.minY
        // Hide 15 of every 20 lines.
        let foldAll = LeoTextProjection(stride(from: 2, to: lines - 20, by: 20).map {
            .hidden(lines: $0..<($0 + 15), placeholder: "15 lines")
        })
        rig.stack.projectionDelegate.resetProbes()

        rig.stack.apply(foldAll)
        rig.layOut()

        let anchor: Int
        switch foldAll.role(ofLine: top) {
        case .visible: anchor = top
        case .placeholder(let range), .hidden(let range): anchor = range.lines.lowerBound
        }
        #expect(try #require(rig.topVisibleLine) == anchor)
        // At the height the top line's text was, and placed by laying out
        // around it: walking to it asks about every line above (Gotcha 2);
        // laying out a screen there asks about a few thousand at most, the
        // same wherever it is.
        let folded = try #require(Self.segmentTop(ofLine: anchor, in: rig)) - rig.textView.visibleRect.minY
        #expect(abs(folded - offset) <= LeoEditorViewStack.anchorTolerance)
        #expect(rig.stack.projectionDelegate.enumerationQueries < top / 2)

        rig.stack.apply(.identity)
        rig.layOut()

        #expect(try #require(rig.topVisibleLine) == anchor)
        let unfolded = try #require(Self.segmentTop(ofLine: anchor, in: rig)) - rig.textView.visibleRect.minY
        #expect(abs(unfolded - offset) <= LeoEditorViewStack.anchorTolerance)
    }

    // MARK: - Overlays

    @Test func overlayFieldFillsItsGapAndTakesFocus() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        // The gap opens where line 10's text was.
        let gapTop = try #require(Self.segmentTop(ofLine: 10, in: rig))
        let field = NSTextField(string: "")
        rig.stack.apply(LeoTextProjection([.gap(beforeLine: 10, height: 120, id: "comment")]))
        rig.stack.setOverlay(field, forGap: "comment")
        rig.layOut()

        let overlay = try #require(rig.stack.overlayView(forGap: "comment"))
        #expect(!overlay.isHidden)
        #expect(overlay.superview === rig.textView)
        // The overlay fills the gap: from where line 10's text was down to where it is.
        #expect(abs(overlay.frame.minY - gapTop) <= Self.tolerance)
        #expect(abs(overlay.frame.height - 120) <= Self.tolerance)
        #expect(abs(overlay.frame.maxY - (try #require(Self.segmentTop(ofLine: 10, in: rig)))) <= Self.tolerance)

        // A click there lands in the field, not the text behind it.
        let content = try #require(rig.window.contentView)
        let center = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
        let hit = try #require(content.hitTest(content.superview?.convert(center, from: nil) ?? center))
        #expect(Self.belongs(hit, to: field), "hit \(type(of: hit))")
        #expect(rig.window.makeFirstResponder(field))
        let editor = try #require(rig.window.firstResponder as? NSTextView)
        #expect(editor.isFieldEditor && editor.delegate === field)
    }

    @Test func overlayHidesOffScreenAndReturnsToItsGap() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(400)))
        defer { rig.close() }
        let gapTop = try #require(Self.segmentTop(ofLine: 10, in: rig))
        rig.stack.apply(LeoTextProjection([.gap(beforeLine: 10, height: 100, id: "comment")]))
        rig.stack.setOverlay(NSView(), forGap: "comment")
        rig.layOut()
        let overlay = try #require(rig.stack.overlayView(forGap: "comment"))
        let frame = overlay.frame
        #expect(abs(frame.minY - gapTop) <= Self.tolerance)

        rig.scroll(toY: 4_000)
        #expect(overlay.isHidden)
        rig.scroll(toY: 0)

        #expect(!overlay.isHidden)
        #expect(abs(overlay.frame.minY - frame.minY) <= Self.tolerance)
    }

    @Test func overlayIsAnAXChildAndHitTests() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Comment")
        rig.stack.apply(LeoTextProjection([.gap(beforeLine: 10, height: 120, id: "comment")]))
        rig.stack.setOverlay(field, forGap: "comment")
        rig.layOut()

        let children = rig.textView.accessibilityChildren() ?? []
        #expect(children.contains { ($0 as AnyObject) === field })

        let center = NSPoint(x: field.bounds.midX, y: field.bounds.midY)
        let onScreen = rig.window.convertPoint(toScreen: field.convert(center, to: nil))
        let hit = try #require(rig.textView.accessibilityHitTest(onScreen))
        #expect(Self.belongs(hit, to: field), "hit \(type(of: hit))")
    }

    /// Whether an accessibility element is `view` or part of it (its cell, a subview).
    private static func belongs(_ element: Any, to view: NSView) -> Bool {
        var current: AnyObject? = element as AnyObject
        for _ in 0..<6 {
            guard let object = current else { return false }
            if object === view { return true }
            if let cell = object as? NSCell {
                current = cell.controlView
            } else if let subview = object as? NSView {
                current = subview.superview
            } else {
                current = (object as? NSAccessibilityElementProtocol)?.accessibilityParent() as AnyObject?
            }
        }
        return false
    }

    @Test func placeholderReadsItsLabelToAccessibility() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        rig.stack.apply(Self.hiding(5..<50))
        rig.layOut()

        let row = rig.textView.accessibilityLine(for: rig.start(ofLine: 5))
        let range = rig.textView.accessibilityRange(forLine: row)
        let hidden = NSRange(location: rig.start(ofLine: 5), length: rig.start(ofLine: 50) - rig.start(ofLine: 5))

        #expect(range == hidden)
        #expect(rig.textView.accessibilityString(for: range) == Self.label)
        // The rows around it read their own text.
        let next = rig.textView.accessibilityRange(forLine: row + 1)
        #expect(next.location == rig.start(ofLine: 50))
    }

    // MARK: - Gutter

    @Test func gutterSkipsHiddenAndFollowsGaps() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        let gutter = try #require(rig.gutter)
        let before = gutter.visibleRows
        let lineHeight = try #require(before.first { $0.line == 1 }).minY - #require(before.first { $0.line == 0 }).minY
        let row22 = try #require(before.first { $0.line == 22 }).minY
        rig.stack.apply(LeoTextProjection([
            .hidden(lines: 5..<20, placeholder: "15 lines"),
            .gap(beforeLine: 22, height: 60, id: "comment"),
        ]))
        rig.layOut()

        let rows = gutter.visibleRows
        let numbered = rows.map(\.line)
        #expect(numbered.prefix(7) == [0, 1, 2, 3, 4, 20, 21])
        #expect(!numbered.contains { (5..<20).contains($0) })
        // Line 22's number sits on its text: 14 rows higher (lines 5 to 19
        // are one placeholder row) and the gap's 60 lower than before.
        let row = try #require(rows.first { $0.line == 22 })
        #expect(abs(row.minY - (row22 - 14 * lineHeight + 60)) <= Self.tolerance)
    }

    // MARK: - Line styles

    @Test func lineStylesUseFullWidthBandFragments() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(40)))
        defer { rig.close() }

        rig.stack.apply(.identity, lineStyles: LeoLineStyles([(lines: 3..<5, style: .added)]))
        rig.layOut()

        let styled = try #require(rig.fragment(ofLine: 3) as? LeoLineBandFragment)
        #expect(styled.style == .added)
        #expect(rig.fragment(ofLine: 4) is LeoLineBandFragment)
        #expect(!(rig.fragment(ofLine: 5) is LeoLineBandFragment))
        let width = try #require(rig.textView.textContainer?.size.width)
        #expect(styled.renderingSurfaceBounds.width >= width - Self.tolerance)
    }

    // MARK: - Performance guard (shared-buffer spike Gotcha 1)

    /// Paragraphs regenerated, and elements asked about, per view by one
    /// keystroke, with two views of a buffer of `length` UTF-16 units: A
    /// holds fold-all applied mid-file (after an unfold-all) plus gaps.
    private func keystrokeCost(length: Int) -> (a: Int, b: Int, queriesA: Int) {
        let line = "a line of filler text for the projection guard\n"
        let count = length / (line as NSString).length
        let buffer = LeoEditorBuffer(text: String(repeating: line, count: count))
        let a = Rig(buffer)
        let b = Rig(buffer)
        defer { a.close(); b.close() }
        let foldAll = LeoTextProjection(stride(from: 1, to: count - 20, by: 20).map {
            .hidden(lines: $0..<($0 + 15), placeholder: "15 lines")
        } + [.gap(beforeLine: 0, height: 30, id: "header"), .gap(beforeLine: count / 2, height: 30, id: "middle")])
        a.scroll(toY: a.textView.frame.height / 2)
        a.stack.apply(foldAll)
        a.layOut()
        a.stack.apply(.identity)
        a.layOut()
        a.stack.apply(foldAll)
        a.layOut()
        a.scroll(toY: 0)
        a.stack.decorations.resetVendedParagraphs()
        b.stack.decorations.resetVendedParagraphs()
        a.stack.projectionDelegate.resetProbes()

        a.textView.setSelectedRange(NSRange(location: a.start(ofLine: 0) + 2, length: 0))
        a.textView.insertText("x", replacementRange: a.textView.selectedRange())
        a.layOut()
        b.layOut()

        return (a.stack.decorations.vendedParagraphs, b.stack.decorations.vendedParagraphs, a.stack.projectionDelegate.enumerationQueries)
    }

    @Test func keystrokeRegeneratesBoundedParagraphsAt1MBWithProjection() {
        let small = keystrokeCost(length: 64_000)
        let large = keystrokeCost(length: 1_000_000)

        // A 400 pt window shows ~30 rows; TextKit 2 lays out about a screen
        // beyond it. 1 MB is ~21,000 lines, so a walk would be obvious.
        let screenfuls = 150
        #expect(large.a > 0 && large.b > 0)
        for count in [large.a, large.b, small.a, small.b] { #expect(count <= screenfuls) }
        // Hidden lines are skipped one query each, so A's queries cover the
        // rows it laid out plus the folds between them: still a screenful's.
        #expect(large.queriesA <= screenfuls * 20)
        // Independent of size: the large buffer costs what the small one does.
        let slack = 8
        #expect(large.a <= small.a + slack)
        #expect(large.b <= small.b + slack)
        #expect(large.queriesA <= small.queriesA + slack * 20)
        Attachment.record(
            "1 MB: paragraphs A \(large.a) B \(large.b), A element queries \(large.queriesA); 64 KB: \(small.a) / \(small.b) / \(small.queriesA)",
            named: "projection-probe.txt"
        )
    }

    // MARK: - Helpers

    /// The top of a caret at the start of `line`, in view coordinates: the
    /// way selection is drawn, not the fragment arithmetic the projection
    /// and `Rig.textTop` share, so it checks that arithmetic.
    private static func segmentTop(ofLine line: Int, in rig: Rig) -> CGFloat? {
        guard let layoutManager = rig.textView.textLayoutManager, let content = layoutManager.textContentManager,
              let location = content.location(layoutManager.documentRange.location, offsetBy: rig.start(ofLine: line)),
              let range = NSTextRange(location: location, end: location) else { return nil }
        layoutManager.ensureLayout(for: NSTextRange(location: location))
        var top: CGFloat?
        layoutManager.enumerateTextSegments(in: range, type: .selection, options: [.rangeNotRequired]) { _, frame, _, _ in
            top = frame.minY + rig.textView.textContainerOrigin.y
            return false
        }
        return top
    }

    /// The caret's rect for the current (empty) selection, in view coordinates.
    private func caretRect(in rig: Rig) -> NSRect? {
        guard let layoutManager = rig.textView.textLayoutManager, let content = layoutManager.textContentManager,
              let location = content.location(layoutManager.documentRange.location, offsetBy: rig.textView.selectedRange().location),
              let range = NSTextRange(location: location, end: location) else { return nil }
        var rect: NSRect?
        layoutManager.enumerateTextSegments(in: range, type: .selection, options: [.rangeNotRequired]) { _, frame, _, _ in
            rect = frame.offsetBy(dx: rig.textView.textContainerOrigin.x, dy: rig.textView.textContainerOrigin.y)
            return false
        }
        return rect
    }
}

/// Returns once the main queue has run what was queued before the call.
@MainActor
private func mainQueueTurn() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
    }
}
