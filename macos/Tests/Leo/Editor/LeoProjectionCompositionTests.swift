import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// A projection applied while an input method composes waits for the
/// composition to end, like a colour pass does: regenerating paragraphs
/// under marked text would disturb it. It keeps up with edits meanwhile.
@MainActor
struct LeoProjectionCompositionTests {
    private typealias Rig = LeoProjectionTestRig

    @Test func applyWaitsForTheCompositionThenLands() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(60)))
        defer { rig.close() }
        let storage = try #require(rig.stack.contentStorage as? LeoEditorContentStorage)
        // Composing at the end of line 10.
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 11) - 1, length: 0))
        rig.textView.setMarkedText("\u{3042}", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        rig.layOut()
        #expect(rig.buffer.hasMarkedText)
        let composing = try #require(rig.fragment(ofLine: 10))
        let marked = rig.textView.markedRange()
        let calls = storage.processEditingCalls
        let projection = LeoTextProjection([
            .gap(beforeLine: 10, height: 40, id: "comment"),
            .hidden(lines: 20..<30, placeholder: "10 lines"),
        ])
        let styles = LeoLineStyles([(lines: 10..<11, style: .added)])

        rig.stack.apply(projection, lineStyles: styles)
        rig.layOut()

        #expect(storage.processEditingCalls == calls)
        #expect(rig.fragment(ofLine: 10) === composing)
        #expect(rig.textView.markedRange() == marked)
        #expect(rig.stack.projection.isIdentity)

        // An edit while it waits moves it with the text.
        rig.buffer.performEditing { rig.buffer.textStorage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "a\nb\n") }
        rig.textView.unmarkText()
        rig.layOut()

        #expect(rig.stack.projection == LeoTextProjection([
            .gap(beforeLine: 12, height: 40, id: "comment"),
            .hidden(lines: 22..<32, placeholder: "10 lines"),
        ]))
        #expect(rig.stack.lineStyles.runs.map(\.lines) == [12..<13])
        #expect(rig.fragment(ofLine: 12) is LeoLineBandFragment)
        #expect(rig.fragment(ofLine: 22) is LeoPlaceholderFragment)
    }
}
