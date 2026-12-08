import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

extension LeoAppEventQueueTests {
/// ⌥-click and ⌥-drag in the editor (engine M2, step 8), through the text
/// view's own `mouseDown` and its tracking loop. Serialized with the other
/// suites that touch the app's event queue: each gesture queues its drags
/// and release first, so the loop the view runs takes them and ends.
@MainActor @Suite
struct LeoMultiCursorGestureTests {
    private typealias Rig = LeoProjectionTestRig

    private static func rig(_ text: String) throws -> (Rig, LeoMultiCursorController) {
        let rig = Rig(LeoEditorBuffer(text: text))
        rig.textView.isMultiCursorEnabled = true
        rig.window.makeFirstResponder(rig.textView)
        return (rig, try #require(rig.textView.multiCursor))
    }

    @Test func optionClickAddsAndRemoves() throws {
        let (rig, controller) = try Self.rig("abcdef\nabcdef\nabcdef\n")
        defer { rig.close() }
        rig.textView.setSelectedRange(NSRange(location: 1, length: 0))
        let target = rig.start(ofLine: 2) + 3
        let point = try Self.point(at: target, in: rig)

        Self.gesture(from: point, through: [], in: rig)

        #expect(controller.selection.carets.map(\.range) == [NSRange(location: 1, length: 0), NSRange(location: target, length: 0)])
        #expect(controller.selection.primary.head == target)

        // A wobble under 3 pt is still a click: the caret goes again.
        Self.gesture(from: point, through: [NSPoint(x: point.x + 1, y: point.y)], in: rig)

        #expect(controller.selection.carets.map(\.range) == [NSRange(location: 1, length: 0)])
        #expect(rig.textView.selectedRange() == NSRange(location: 1, length: 0))
    }

    @Test func optionDragColumnOverShortLine() throws {
        let (rig, controller) = try Self.rig("abcdef\nab\nabcdef\n")
        defer { rig.close() }
        let start = try Self.point(at: 1, in: rig)
        let end = try Self.point(at: rig.start(ofLine: 2) + 4, in: rig)
        let middle = NSPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)

        Self.gesture(from: start, through: [middle, end], in: rig)

        // Line 1 is two characters long: its column ends at its end.
        #expect(controller.selection.carets.map(\.range) == [
            NSRange(location: 1, length: 3), NSRange(location: 8, length: 1), NSRange(location: 11, length: 3),
        ])
        #expect(controller.selection.primary.range == NSRange(location: 11, length: 3))
        #expect(rig.textView.selectedRanges.map(\.rangeValue) == controller.selection.carets.map(\.range))
    }

    @Test func optionDragAcrossAFoldSkipsItsHiddenLines() async throws {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        rig.view.window.makeFirstResponder(rig.textView)
        let controller = try #require(rig.textView.multiCursor)
        await rig.controller.fold(at: 5)
        rig.view.layOut()
        let start = try Self.point(at: rig.start(ofLine: 4) + 2, in: rig.view)
        let end = try Self.point(at: rig.start(ofLine: 10) + 2, in: rig.view)

        Self.gesture(from: start, through: [end], in: rig.view)

        let lines = controller.selection.carets.map { rig.buffer.lineIndex.line(at: $0.head) }
        #expect(lines == [4, 5, 10])
        #expect(rig.isFolded(5))
    }

    // MARK: - Helpers

    /// Where a caret at `location` sits, in window coordinates (a click there puts it there).
    private static func point(at location: Int, in rig: Rig) throws -> NSPoint {
        let textView = rig.textView
        let layoutManager = try #require(textView.textLayoutManager)
        let content = try #require(layoutManager.textContentManager)
        let position = try #require(content.location(layoutManager.documentRange.location, offsetBy: location))
        layoutManager.ensureLayout(for: NSTextRange(location: position))
        var found: NSRect?
        layoutManager.enumerateTextSegments(in: NSTextRange(location: position), type: .standard, options: [.rangeNotRequired]) { _, rect, _, _ in
            found = rect
            return false
        }
        let rect = try #require(found)
        let origin = textView.textContainerOrigin
        return textView.convert(NSPoint(x: rect.minX + origin.x, y: rect.midY + origin.y), to: nil)
    }

    /// ⌥-press at `start`, drags through `points`, and a release at the last
    /// one, through the view's own `mouseDown` (window coordinates).
    private static func gesture(from start: NSPoint, through points: [NSPoint], in rig: Rig) {
        let window = rig.window
        func event(_ type: NSEvent.EventType, at point: NSPoint) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [.option], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
        }
        for point in points {
            if let drag = event(.leftMouseDragged, at: point) { window.postEvent(drag, atStart: false) }
        }
        if let up = event(.leftMouseUp, at: points.last ?? start) { window.postEvent(up, atStart: false) }
        if let down = event(.leftMouseDown, at: start) { rig.textView.mouseDown(with: down) }
        window.discardEvents(matching: [.leftMouseDragged, .leftMouseUp], before: nil)
    }
}
}
