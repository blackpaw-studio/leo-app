import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The gutter follows the text: one row per layout fragment, at the
/// fragment's own position, numbered by its line. Invariants, not pixels.
@MainActor
struct LeoEditorGutterTests {
    private struct Rig {
        let window: NSWindow
        let host: LeoEditorContentHostView
        let textView: LeoEditorTextView
        let scrollView: NSScrollView
        let gutter: LeoEditorGutterView
    }

    private func rig(size: NSSize = NSSize(width: 600, height: 400)) throws -> Rig {
        let (scrollView, textView) = LeoEditorTextView.make()
        let host = LeoEditorContentHostView(textScrollView: scrollView, textView: textView)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        // ARC owns it: the default would release it again on close.
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        return Rig(window: window, host: host, textView: textView, scrollView: scrollView, gutter: try #require(host.gutter))
    }

    private func numbered(_ count: Int) -> String {
        (1...count).map { "line \($0)" }.joined(separator: "\n")
    }

    /// The layout fragments of the visible text, with their frames in gutter coordinates.
    private func fragmentFrames(of rig: Rig) throws -> [(offset: Int, frame: NSRect)] {
        let layoutManager = try #require(rig.textView.textLayoutManager)
        let content = try #require(layoutManager.textContentManager)
        var result: [(Int, NSRect)] = []
        let origin = rig.textView.textContainerOrigin
        layoutManager.enumerateTextLayoutFragments(from: layoutManager.documentRange.location, options: [.ensuresLayout]) { fragment in
            var frame = fragment.layoutFragmentFrame
            frame.origin.x += origin.x
            frame.origin.y += origin.y
            let inGutter = rig.gutter.convert(frame, from: rig.textView)
            if inGutter.minY > rig.gutter.bounds.maxY { return false }
            result.append((content.offset(from: layoutManager.documentRange.location, to: fragment.rangeInElement.location), inGutter))
            return true
        }
        return result
    }

    @Test func eachRowSitsAtItsFragmentsTop() throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.load(numbered(30), keepingSelection: false)
        rig.host.layoutSubtreeIfNeeded()

        let rows = rig.gutter.visibleRows
        let fragments = try fragmentFrames(of: rig)
        #expect(rows.count > 5)
        for (row, fragment) in zip(rows, fragments) {
            #expect(row.minY == fragment.frame.minY)
            #expect(row.height == fragment.frame.height)
            #expect(rig.textView.lineIndex.line(at: fragment.offset) == row.line)
        }
    }

    @Test func aWrappedLineIsNumberedOnce() throws {
        let rig = try rig(size: NSSize(width: 160, height: 400))
        defer { rig.window.close() }
        let wrapped = Array(repeating: "wrapping", count: 10).joined(separator: " ")
        rig.textView.load("\(wrapped)\nsecond\nthird", keepingSelection: false)
        rig.host.layoutSubtreeIfNeeded()

        let rows = rig.gutter.visibleRows
        #expect(rows.map(\.line) == [0, 1, 2])
        // It did wrap: the first row is several lines tall, the others one.
        #expect(rows[0].height > rows[1].height * 2)
        #expect(rows[1].height == rows[2].height)
    }

    @Test func aTrailingNewlineOpensANumberedLastLine() throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.load("a\nb\n", keepingSelection: false)
        rig.host.layoutSubtreeIfNeeded()

        #expect(rig.gutter.visibleRows.map(\.line) == [0, 1, 2])
    }

    @Test func theGutterWidensWhenTheLineCountGainsADigit() throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.load(numbered(99), keepingSelection: false)
        let narrow = rig.gutter.fittingWidth
        rig.textView.load(numbered(100), keepingSelection: false)
        let wide = rig.gutter.fittingWidth

        #expect(wide > narrow)
        // Typing the hundredth line widens it too, not just a reload.
        rig.textView.load(numbered(99), keepingSelection: false)
        rig.textView.setSelectedRange(NSRange(location: (rig.textView.string as NSString).length, length: 0))
        rig.textView.insertText("\nline 100", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(rig.gutter.fittingWidth == wide)
    }

    @Test func rowsFollowAScroll() throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.load(numbered(300), keepingSelection: false)
        rig.host.layoutSubtreeIfNeeded()
        let before = rig.gutter.visibleRows

        rig.scrollView.contentView.scroll(to: NSPoint(x: 0, y: 1000))
        rig.scrollView.reflectScrolledClipView(rig.scrollView.contentView)
        rig.host.layoutSubtreeIfNeeded()
        let after = rig.gutter.visibleRows

        #expect(before.first?.line == 0)
        let first = try #require(after.first)
        #expect(first.line > 20)
        // Every row is in view, and the first holds the clip view's top edge.
        #expect(after.allSatisfy { $0.minY + $0.height > 0 && $0.minY < rig.gutter.bounds.height })
        #expect(first.minY <= 0 && first.minY + first.height > 0)
    }

    /// Rows are the visible lines, however deep in a big file the view sits:
    /// none above the clip view's top edge, and a handful, not a pass over
    /// everything before it.
    @Test func aDeepScrollRowsOnlyTheVisibleLines() throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.load(numbered(60_000), keepingSelection: false)
        rig.host.layoutSubtreeIfNeeded()

        let deep = rig.textView.frame.height * 0.8
        rig.scrollView.contentView.scroll(to: NSPoint(x: 0, y: deep))
        rig.scrollView.reflectScrolledClipView(rig.scrollView.contentView)
        let rows = rig.gutter.visibleRows

        let first = try #require(rows.first)
        #expect(first.line > 30_000)
        #expect(rows.count < 100)
        #expect(rows.allSatisfy { $0.minY + $0.height > 0 && $0.minY < rig.gutter.bounds.height })
    }

    @Test func barRectsCoverExactlyTheChangedLines() {
        let rows = (0..<10).map { LeoGutterRow(line: $0, minY: CGFloat($0) * 20, height: 20, firstLineHeight: 20) }
        let lane = LeoChangeBarLane()
        lane.changes = [.added(lines: 1..<3), .modified(lines: 5..<6)]

        let bars = lane.bars(for: rows)

        let added = bars.filter { $0.kind == .added }.map(\.rect)
        let modified = bars.filter { $0.kind == .modified }.map(\.rect)
        #expect(added.map(\.minY) == [20, 40])
        #expect(added.allSatisfy { $0.height == 20 })
        #expect(modified.map(\.minY) == [100])
        #expect(bars.count == 3)
    }

    @Test func aDeletionMarksTheSeamBetweenTwoLines() {
        let rows = (0..<5).map { LeoGutterRow(line: $0, minY: CGFloat($0) * 20, height: 20, firstLineHeight: 20) }
        let lane = LeoChangeBarLane()
        lane.changes = [.deleted(afterLine: 1)]

        let seam = lane.bars(for: rows).first { $0.kind == .deleted }?.rect

        #expect(seam?.midY == 40)
        // Above the first line, it sits on the top edge.
        lane.changes = [.deleted(afterLine: -1)]
        #expect(lane.bars(for: rows).first { $0.kind == .deleted }?.rect.midY == 0)
    }
}
