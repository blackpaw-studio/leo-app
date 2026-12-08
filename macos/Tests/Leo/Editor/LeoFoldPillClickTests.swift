import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

extension LeoAppEventQueueTests {
/// A click on a fold's pill (engine M2, plan step 4), through the text
/// view's own `mouseDown`. Serialized with the other suites that touch the
/// app's event queue: the click queues its release first, so a click the
/// view tracks itself ends instead of waiting for one.
@MainActor @Suite
struct LeoFoldPillClickTests {
    @Test func pillClickUnfolds() async throws {
        let rig = LeoFoldTestRig()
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

    /// A click at `point` (window coordinates) through the view's own `mouseDown`.
    private static func click(at point: NSPoint, in rig: LeoFoldTestRig) {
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
}
