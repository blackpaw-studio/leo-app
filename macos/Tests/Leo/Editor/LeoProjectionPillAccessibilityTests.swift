import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// VoiceOver can open a pill: each one in view is a button child of the
/// text view whose press reveals it (or asks the view's owner to).
@MainActor
struct LeoProjectionPillAccessibilityTests {
    private typealias Rig = LeoProjectionTestRig

    private static func pill(in rig: Rig) -> NSAccessibilityElement? {
        (rig.textView.accessibilityChildren() ?? []).lazy
            .compactMap { $0 as? NSAccessibilityElement }
            .first { $0.accessibilityRole() == .button }
    }

    @Test func aPillIsAButtonWhosePressReveals() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        var asked: [Range<Int>] = []
        rig.stack.onRevealHidden = { asked.append($0.hidden.lines) }
        rig.stack.apply(LeoTextProjection([.hidden(lines: 5..<50, placeholder: "Show 45 unchanged lines")]))
        rig.layOut()

        let pill = try #require(Self.pill(in: rig))
        #expect(pill.accessibilityLabel() == "Show 45 lines")
        #expect(pill.accessibilityPerformPress())
        #expect(asked == [5..<50])

        // With no owner, the press expands it here.
        rig.stack.onRevealHidden = nil
        #expect(pill.accessibilityPerformPress())
        #expect(rig.stack.projection.hiddenRanges.isEmpty)
        #expect(Self.pill(in: rig) == nil)
    }
}
