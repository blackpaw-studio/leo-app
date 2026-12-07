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

    @Test func aColourPassRegeneratesParagraphsInsideATransaction() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(200)))
        defer { rig.close() }
        let storage = try #require(rig.stack.contentStorage as? LeoEditorContentStorage)
        let calls = storage.processEditingCalls

        rig.buffer.highlightsDidChange(in: NSRange(location: 0, length: rig.buffer.lineIndex.length))
        rig.layOut()

        #expect(storage.processEditingCalls > calls, "the colour pass reached the view")
        #expect(storage.attributePassesOutsideTransaction == 0)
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
    }
}
