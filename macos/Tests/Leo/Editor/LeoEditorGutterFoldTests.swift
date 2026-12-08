import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The gutter's fold lane (engine M2, plan step 5): a chevron on every fold
/// start in view, dimmed while open and accent-coloured while folded, which a
/// click toggles. Invariants against the layout, not pixels.
@MainActor
struct LeoEditorGutterFoldTests {
    private typealias Rig = LeoFoldTestRig

    private func readyRig() async -> Rig {
        let rig = Rig()
        await rig.controller.refreshRanges()
        rig.view.layOut()
        return rig
    }

    @Test func chevronOnEveryFoldStartInViewport() async throws {
        let rig = await readyRig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)

        let chevrons = gutter.foldChevrons
        #expect(chevrons.map(\.line) == [1, 2, 5])
        #expect(chevrons.allSatisfy { !$0.isFolded })
        #expect(chevrons.allSatisfy { gutter.bounds.contains($0.rect) })
    }

    @Test func collapsedChevronOnFoldedHeader() async throws {
        let rig = await readyRig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)

        await rig.controller.fold(at: 3)
        rig.view.layOut()

        #expect(gutter.foldChevrons.map(\.line) == [1, 2, 5])
        #expect(gutter.foldChevrons.map(\.isFolded) == [false, true, false])
    }

    /// A folded outer block hides its inner headers: their rows are gone, so are their chevrons.
    @Test func hiddenHeadersHaveNoChevron() async throws {
        let rig = await readyRig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)

        await rig.controller.fold(at: 1)
        rig.view.layOut()

        #expect(gutter.foldChevrons.map(\.line) == [1])
        #expect(gutter.foldChevrons.map(\.isFolded) == [true])
    }

    @Test func clickTogglesFold() async throws {
        let rig = await readyRig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)
        let header = try #require(gutter.foldChevrons.first { $0.line == 2 })

        Self.click(gutter, at: NSPoint(x: header.rect.midX, y: header.rect.midY), in: rig)
        #expect(rig.isFolded(2))
        rig.view.layOut()
        #expect(rig.hiddenLines == [3..<5])

        let folded = try #require(gutter.foldChevrons.first { $0.line == 2 })
        Self.click(gutter, at: NSPoint(x: folded.rect.midX, y: folded.rect.midY), in: rig)
        #expect(!rig.isFolded(2))
        #expect(rig.hiddenLines.isEmpty)
    }

    @Test func clickOutsideAChevronFoldsNothing() async throws {
        let rig = await readyRig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)
        // The line-number lane, row of the header at line 2.
        let row = try #require(gutter.visibleRows.first { $0.line == 2 })

        Self.click(gutter, at: NSPoint(x: gutter.changeBars.width + 4, y: row.minY + 2), in: rig)

        #expect(rig.controller.model.folded.isEmpty)
    }

    /// 1-based, the header at line 3 and the next row at line 6: what a user reads down the gutter.
    @Test func numbersSkipHiddenLines() async throws {
        let rig = await readyRig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)

        await rig.controller.fold(at: 3)
        rig.view.layOut()

        #expect(gutter.visibleRows.prefix(5).map { $0.line + 1 } == [1, 2, 3, 6, 7])
    }

    @Test func chevronYEqualsHeaderFragmentY() async throws {
        let rig = await readyRig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)
        await rig.controller.fold(at: 3)
        rig.view.layOut()

        #expect(gutter.foldChevrons.count == 3)
        for chevron in gutter.foldChevrons {
            let fragment = try #require(rig.view.fragment(ofLine: chevron.line))
            let origin = rig.textView.textContainerOrigin
            let frame = gutter.convert(
                fragment.layoutFragmentFrame.offsetBy(dx: origin.x, dy: origin.y), from: rig.textView
            )
            let firstLine = try #require(fragment.textLineFragments.first?.typographicBounds)
            let lineMidY = frame.minY + firstLine.minY + firstLine.height / 2
            // Centred on the header's first line, whatever the symbol's size.
            #expect(abs(chevron.rect.midY - lineMidY) <= 0.5, "line \(chevron.line)")
        }
    }

    @Test func eachChevronIsAButtonSayingWhatItDoes() async throws {
        let rig = await readyRig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)
        await rig.controller.fold(at: 3)
        rig.view.layOut()

        let elements = try #require(gutter.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(elements.map { $0.accessibilityRole() } == [.button, .button, .button])
        #expect(elements.map { $0.accessibilityLabel() } == ["Fold lines 2–12", "Unfold lines 3–5", "Fold lines 6–10"])

        // Pressing the folded one opens it.
        guard elements.count == 3 else { return }
        #expect(elements[1].accessibilityPerformPress())
        #expect(!rig.isFolded(2))
    }

    /// A diff side keeps its own lanes: no fold lane.
    @Test func lanesCanLeaveFoldsOut() throws {
        let (scrollView, textView) = LeoEditorTextView.make()
        let gutter = LeoEditorGutterView(scrollView: scrollView, textView: textView, lanes: { numbers, _ in [numbers] })
        #expect(gutter.lanes.count == 1)
        #expect(gutter.foldChevrons.isEmpty)
    }

    @Test func defaultLanesAreBarsNumbersFolds() throws {
        let rig = Rig()
        defer { rig.close() }
        let gutter = try #require(rig.view.gutter)

        #expect(gutter.lanes.count == 3)
        #expect(gutter.lanes[0] === gutter.changeBars)
        #expect(gutter.lanes[1] === gutter.lineNumbers)
        #expect(gutter.lanes[2] === gutter.foldLane)
    }

    /// A click at `point` (gutter coordinates) through the gutter's own `mouseDown`.
    private static func click(_ gutter: LeoEditorGutterView, at point: NSPoint, in rig: Rig) {
        let window = rig.view.window
        let inWindow = gutter.convert(point, to: nil)
        guard let down = NSEvent.mouseEvent(
            with: .leftMouseDown, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ) else { return }
        gutter.mouseDown(with: down)
    }
}
