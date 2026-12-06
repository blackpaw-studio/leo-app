import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// A view showing another buffer starts with no projection and no overlays:
/// the old text's comment boxes never reappear on the new text's gaps, even
/// when a gap id repeats ("hunk-0").
@MainActor
struct LeoProjectionBufferChangeTests {
    private typealias Rig = LeoProjectionTestRig

    @Test func overlaysLeaveWithTheirBuffer() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        let box = NSView()
        rig.stack.apply(LeoTextProjection([.gap(beforeLine: 10, height: 80, id: "hunk-0")]))
        rig.stack.setOverlay(box, forGap: "hunk-0")
        rig.layOut()
        #expect(box.window === rig.window)

        rig.textView.show(LeoEditorBuffer(text: Rig.numbered(80)))
        rig.stack.apply(LeoTextProjection([.gap(beforeLine: 5, height: 80, id: "hunk-0")]))
        rig.layOut()

        #expect(rig.stack.overlayView(forGap: "hunk-0") == nil)
        #expect(rig.stack.shownOverlays.isEmpty)
        #expect(box.window == nil)
        #expect(!rig.textView.subviews.contains { $0 is LeoGapOverlayView })
    }
}
