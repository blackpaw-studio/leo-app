import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Multi-cursor on an editor view with folds (its `LeoFoldController` installed).
extension LeoMultiCursorControllerTests {
    /// ⌘D onto a match inside a folded block is a jump (decision 3): the fold
    /// opens, the match is selected as the new primary, and the selection
    /// stays where ⌘D put it once the view has settled.
    @Test func commandDOntoMatchInsideFoldOpensItAndKeepsTheMatchSelected() async throws {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let carets = try #require(rig.textView.multiCursor)
        // `init(id: Int) {` (line 2) folds `self.id = id` (line 3) away.
        let parameter = NSRange(location: rig.start(ofLine: 2) + 9, length: 2)
        let match = NSRange(location: rig.start(ofLine: 3) + 13, length: 2)
        await rig.controller.fold(at: 2)
        #expect(rig.hiddenLines == [3..<5])
        carets.setSelection(LeoMultiSelection([LeoCaret(anchor: parameter.location, head: NSMaxRange(parameter))]))

        carets.selectNextOccurrence()
        await LeoFoldTestRig.mainQueueTurns()
        rig.view.layOut()

        #expect(!rig.isFolded(2))
        #expect(rig.hiddenLines.isEmpty)
        #expect(carets.selection.carets.map(\.range) == [parameter, match])
        #expect(carets.selection.primary.range == match)
        #expect(rig.textView.selectedRanges.map(\.rangeValue) == [parameter, match])
    }
}
