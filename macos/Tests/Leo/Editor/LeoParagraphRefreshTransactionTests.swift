import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// A view regenerates paragraphs (a colour pass, a projection change) inside
/// an editing transaction of its content storage, the only place TextKit 2
/// brings the layout manager in step with the paragraphs it replaced. Outside
/// one, macOS 26.2 keeps a fragment whose paragraph is gone; laying out the
/// viewport over it then spins forever (CI run 47720667428).
@MainActor
struct LeoParagraphRefreshTransactionTests {
    private typealias Rig = LeoProjectionTestRig
    private static let fold = LeoTextProjection([.hidden(lines: 5..<50, placeholder: "Show 45 unchanged lines")])

    @Test func aColourPassRegeneratesParagraphsInsideATransaction() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(200)))
        defer { rig.close() }
        let storage = try #require(rig.stack.contentStorage as? LeoEditorContentStorage)
        let calls = storage.processEditingCalls

        rig.buffer.highlightsDidChange(in: Self.whole(rig))
        rig.layOut()

        #expect(storage.processEditingCalls > calls, "the colour pass reached the view")
        #expect(storage.attributePassesOutsideTransaction == 0)
        #expect(Self.viewportFragmentsWithoutElement(rig) == 0)
    }

    @Test func aProjectionChangeRegeneratesParagraphsInsideATransaction() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(200)))
        defer { rig.close() }
        let storage = try #require(rig.stack.contentStorage as? LeoEditorContentStorage)
        let calls = storage.processEditingCalls

        rig.stack.apply(
            LeoTextProjection([.hidden(lines: 20..<150, placeholder: "130 lines"), .gap(beforeLine: 10, height: 40, id: "comment")]),
            lineStyles: LeoLineStyles([(lines: 0..<5, style: .added)]))
        rig.layOut()

        #expect(storage.processEditingCalls > calls, "the projection reached the view")
        #expect(storage.attributePassesOutsideTransaction == 0)
        #expect(Self.viewportFragmentsWithoutElement(rig) == 0)
    }

    /// The caret selection snapping leaves on a placeholder row the owner
    /// keeps hidden stays put through a colour pass: the transaction around
    /// it is not a user move, so nothing asks to reveal the fold.
    @Test func aColourPassLeavesACaretOnAKeptPlaceholderAlone() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        var asked: [Range<Int>] = []
        rig.stack.onRevealHidden = { asked.append($0.hidden.lines) }
        rig.stack.apply(Self.fold)
        rig.layOut()
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 4) + 3, length: 0))
        rig.textView.moveDown(nil)
        let caret = rig.textView.selectedRange()
        #expect(caret == NSRange(location: rig.start(ofLine: 5), length: 0), "snapping put the caret on the row")
        asked = []

        rig.buffer.highlightsDidChange(in: Self.whole(rig))
        rig.layOut()

        #expect(asked.isEmpty)
        #expect(rig.stack.projection == Self.fold)
        #expect(rig.textView.selectedRange() == caret)
        #expect(Self.viewportFragmentsWithoutElement(rig) == 0)
    }

    private static func whole(_ rig: Rig) -> NSRange {
        NSRange(location: 0, length: rig.buffer.lineIndex.length)
    }

    /// Fragments laid out in the viewport whose paragraph is gone (the 26.2
    /// orphan: `textElement` nil, its range read as empty).
    private static func viewportFragmentsWithoutElement(_ rig: Rig) -> Int {
        guard let layoutManager = rig.textView.textLayoutManager,
              let viewport = layoutManager.textViewportLayoutController.viewportRange else { return 0 }
        var orphans = 0
        layoutManager.enumerateTextLayoutFragments(from: viewport.location, options: []) { fragment in
            if fragment.textElement == nil { orphans += 1 }
            return fragment.rangeInElement.location.compare(viewport.endLocation) == .orderedAscending
                && fragment.textElement != nil
        }
        return orphans
    }
}
