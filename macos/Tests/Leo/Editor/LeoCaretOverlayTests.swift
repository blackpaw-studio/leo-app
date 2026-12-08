import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The carets AppKit can't draw (engine M2, step 8): the overlay shows an
/// insertion indicator for each one in view, where TextKit puts the caret,
/// and only while the view has the keyboard in the key window.
@MainActor
struct LeoCaretOverlayTests {
    private typealias Rig = LeoProjectionTestRig

    private static func rig() throws -> (Rig, LeoMultiCursorController) {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(200)))
        rig.textView.isMultiCursorEnabled = true
        rig.window.makeFirstResponder(rig.textView)
        return (rig, try #require(rig.textView.multiCursor))
    }

    /// The carets the overlay shows, by offset.
    private static func shown(_ controller: LeoMultiCursorController) -> [Int] {
        controller.caretOverlay.shown.map(\.location).sorted()
    }

    @Test func drawsOnlyCaretsInViewport() throws {
        let (rig, controller) = try Self.rig()
        defer { rig.close() }
        let first = rig.start(ofLine: 1), second = rig.start(ofLine: 2), far = rig.start(ofLine: 180)
        // All empty: AppKit draws the primary itself.
        controller.setSelection(LeoMultiSelection([LeoCaret(first), LeoCaret(second), LeoCaret(far)], primary: LeoCaret(first)))
        rig.layOut()

        #expect(Self.shown(controller) == [second], "the primary is AppKit's; line 180 is out of view")

        rig.scroll(toY: try #require(rig.textTop(ofLine: 175)))

        #expect(Self.shown(controller) == [far])
    }

    @Test func drawsThePrimaryWhenAppKitShowsOnlySelections() throws {
        let (rig, controller) = try Self.rig()
        defer { rig.close() }
        let selected = LeoCaret(anchor: rig.start(ofLine: 1), head: rig.start(ofLine: 1) + 4)
        let primary = LeoCaret(rig.start(ofLine: 3))
        controller.setSelection(LeoMultiSelection([selected, primary], primary: primary))
        rig.layOut()

        #expect(rig.textView.selectedRanges.map(\.rangeValue) == [selected.range])
        #expect(Self.shown(controller) == [primary.head])
    }

    @Test func caretRectMatchesTextSegment() throws {
        let (rig, controller) = try Self.rig()
        defer { rig.close() }
        let carets = [rig.start(ofLine: 2) + 3, rig.start(ofLine: 5) + 1, rig.start(ofLine: 7)]
        controller.setSelection(LeoMultiSelection(carets.map(LeoCaret.init), primary: LeoCaret(carets[0])))
        rig.layOut()
        let shown = controller.caretOverlay.shown
        #expect(shown.map(\.location).sorted() == [carets[1], carets[2]])

        for caret in shown {
            let segment = try #require(Self.segment(at: caret.location, in: rig.textView))
            let frame = caret.view.frame
            #expect(frame.minX == segment.minX)
            #expect(frame.minY == segment.minY)
            #expect(frame.height == segment.height)
            #expect(caret.view.superview === rig.textView)
        }
    }

    @Test func hidesWhenWindowResignsKey() throws {
        let (rig, controller) = try Self.rig()
        defer { rig.close() }
        controller.setSelection(LeoMultiSelection([LeoCaret(rig.start(ofLine: 1)), LeoCaret(rig.start(ofLine: 2))]))
        let center = NotificationCenter.default
        center.post(name: NSWindow.didBecomeKeyNotification, object: rig.window)
        rig.layOut()
        let carets = controller.caretOverlay.shown.map(\.view)
        #expect(carets.count == 1)
        #expect(Self.modes(carets) == [.automatic])

        center.post(name: NSWindow.didResignKeyNotification, object: rig.window)
        #expect(Self.modes(carets) == [.hidden])

        center.post(name: NSWindow.didBecomeKeyNotification, object: rig.window)
        #expect(Self.modes(carets) == [.automatic])

        // Another view taking the keyboard hides them too.
        let other = NSTextField()
        rig.host.addSubview(other)
        rig.window.makeFirstResponder(other)
        #expect(Self.modes(carets) == [.hidden])
    }

    @Test func collapsingRemovesEveryOverlayCaret() throws {
        let (rig, controller) = try Self.rig()
        defer { rig.close() }
        controller.setSelection(LeoMultiSelection([LeoCaret(rig.start(ofLine: 1)), LeoCaret(rig.start(ofLine: 2))]))
        rig.layOut()
        let views = controller.caretOverlay.shown.map(\.view)
        #expect(views.count == 1)

        controller.collapse()

        #expect(controller.caretOverlay.shown.isEmpty)
        #expect(views.allSatisfy { $0.isHidden && $0.superview === rig.textView }, "pooled, hidden")
    }

    private enum Mode { case automatic, hidden, other }

    /// How each overlay caret shows: the indicator's own display mode
    /// (macOS 14 and later), else whether the plain bar is hidden.
    private static func modes(_ views: [NSView]) -> [Mode] {
        views.map { view in
            if #available(macOS 14, *), let indicator = view as? NSTextInsertionIndicator {
                switch indicator.displayMode {
                case .automatic: return .automatic
                case .hidden: return .hidden
                default: return .other
                }
            }
            return view.isHidden ? .hidden : .automatic
        }
    }

    /// Where TextKit puts a caret at `location`, in the view's coordinates.
    private static func segment(at location: Int, in textView: LeoEditorTextView) -> NSRect? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let position = content.location(layoutManager.documentRange.location, offsetBy: location) else { return nil }
        var found: NSRect?
        layoutManager.enumerateTextSegments(in: NSTextRange(location: position), type: .standard, options: [.rangeNotRequired]) { _, rect, _, _ in
            found = rect
            return false
        }
        let origin = textView.textContainerOrigin
        return found.map { NSRect(x: $0.minX + origin.x, y: $0.minY + origin.y, width: $0.width, height: $0.height) }
    }
}
