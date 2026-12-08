import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The multi-cursor editing core on the production text view (engine M2,
/// step 7): a keystroke edits every caret once as one undo step, undo and
/// redo bring every caret back, and the model and AppKit's selection agree.
/// Window-backed, on a real buffer.
@MainActor
struct LeoMultiCursorControllerTests {
    private typealias Rig = LeoProjectionTestRig

    private static let threeLines = "aaa\nbbb\nccc\n"
    /// One caret after the first character of each line; the last is primary.
    private static let threeCarets = LeoMultiSelection([LeoCaret(1), LeoCaret(5), LeoCaret(9)])

    /// A rig whose view has multi-cursor on (as an editor tab's does).
    private static func rig(_ text: String = threeLines, buffer: LeoEditorBuffer? = nil) -> Rig {
        let rig = Rig(buffer ?? LeoEditorBuffer(text: text))
        rig.textView.isMultiCursorEnabled = true
        return rig
    }

    private static func controller(_ rig: Rig) throws -> LeoMultiCursorController {
        try #require(rig.textView.multiCursor)
    }

    private static func heads(_ selection: LeoMultiSelection) -> [Int] { selection.carets.map(\.head) }

    /// What AppKit holds: every non-empty range, or the primary when all are carets.
    private static func mirror(of selection: LeoMultiSelection) -> [NSRange] {
        let nonEmpty = selection.carets.filter { !$0.isEmpty }.map(\.range)
        return nonEmpty.isEmpty ? [selection.primary.range] : nonEmpty
    }

    private static func appKitRanges(_ rig: Rig) -> [NSRange] { rig.textView.selectedRanges.map(\.rangeValue) }

    private static func type(_ text: String, in rig: Rig) {
        rig.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // MARK: - Typing and undo

    @Test func typingAtThreeCaretsEditsAllOnce() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        controller.setSelection(Self.threeCarets)
        let editsBefore = rig.stack.characterEdits

        Self.type("x", in: rig)

        #expect(rig.buffer.text == "axaa\nbxbb\ncxcc\n")
        #expect(Self.heads(controller.selection) == [2, 7, 12])
        #expect(controller.selection.primary.head == 12)
        #expect(rig.stack.characterEdits - editsBefore == 1)
        #expect(Self.appKitRanges(rig) == Self.mirror(of: controller.selection))
    }

    @Test func oneUndoRestoresTextAndAllCarets() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        controller.setSelection(Self.threeCarets)
        Self.type("x", in: rig)

        rig.textView.undo(nil)

        #expect(rig.buffer.text == Self.threeLines)
        #expect(controller.selection == Self.threeCarets)
        #expect(Self.appKitRanges(rig) == Self.mirror(of: Self.threeCarets))
    }

    @Test func redoReappliesTextAndCarets() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        controller.setSelection(Self.threeCarets)
        Self.type("x", in: rig)
        let typed = controller.selection

        rig.textView.undo(nil)
        rig.textView.redo(nil)

        #expect(rig.buffer.text == "axaa\nbxbb\ncxcc\n")
        #expect(controller.selection == typed)
        #expect(Self.appKitRanges(rig) == Self.mirror(of: typed))
    }

    @Test func consecutiveKeystrokesAreSeparateUndoSteps() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        controller.setSelection(Self.threeCarets)
        Self.type("x", in: rig)
        let afterX = controller.selection
        Self.type("y", in: rig)
        #expect(rig.buffer.text == "axyaa\nbxybb\ncxycc\n")

        rig.textView.undo(nil)
        #expect(rig.buffer.text == "axaa\nbxbb\ncxcc\n")
        #expect(controller.selection == afterX)

        rig.textView.undo(nil)
        #expect(rig.buffer.text == Self.threeLines)
        #expect(controller.selection == Self.threeCarets)
    }

    @Test func refusedEditLeavesTextAndCarets() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let refuser = Refuser()
        rig.textView.delegate = refuser
        let controller = try Self.controller(rig)
        controller.setSelection(Self.threeCarets)

        Self.type("x", in: rig)
        rig.textView.doCommand(by: #selector(NSResponder.deleteBackward(_:)))

        #expect(rig.buffer.text == Self.threeLines)
        #expect(controller.selection == Self.threeCarets)
        #expect(Self.appKitRanges(rig) == Self.mirror(of: Self.threeCarets))
        #expect(!rig.buffer.undoManager.canUndo)
    }

    /// The pane's gate: it refuses through the single-range delegate method only.
    private final class Refuser: NSObject, NSTextViewDelegate {
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            false
        }
    }

    // MARK: - Input method

    @Test func markedTextWithThreeCaretsCollapsesFirstNoLostText() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        let primary = LeoCaret(5)
        controller.setSelection(LeoMultiSelection([LeoCaret(1), primary, LeoCaret(9)], primary: primary))

        rig.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(controller.selection.carets.count == 1)
        #expect(rig.textView.markedRange() == NSRange(location: 5, length: 1))

        Self.type("日本", in: rig)

        #expect(rig.buffer.text == "aaa\nb日本bb\nccc\n")
        #expect(!rig.textView.hasMarkedText())
        #expect(controller.selection.carets.count == 1)
    }

    // MARK: - Commands

    @Test func escCollapsesToPrimary() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        let primary = LeoCaret(5)
        controller.setSelection(LeoMultiSelection([LeoCaret(1), primary, LeoCaret(9)], primary: primary))

        rig.textView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))

        #expect(controller.selection == LeoMultiSelection([primary]))
        #expect(Self.appKitRanges(rig) == [NSRange(location: 5, length: 0)])

        // Through the menu or a direct call too.
        controller.setSelection(Self.threeCarets)
        rig.textView.cancelOperation(nil)
        #expect(controller.selection == LeoMultiSelection([LeoCaret(9)]))
    }

    @Test func shiftRightExtendsEach() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        controller.setSelection(LeoMultiSelection([LeoCaret(0), LeoCaret(4), LeoCaret(8)]))

        rig.textView.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
        rig.textView.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))

        let expected = [NSRange(location: 0, length: 2), NSRange(location: 4, length: 2), NSRange(location: 8, length: 2)]
        #expect(controller.selection.carets.map(\.range) == expected)
        #expect(Self.appKitRanges(rig) == expected)
        #expect(rig.buffer.text == Self.threeLines)
    }

    @Test func downMovesEachKeepsGoalColumn() throws {
        // Carets at column 5 of lines 0 and 2; lines 1 and 3 are shorter.
        let rig = Self.rig("abcdef\nab\nabcdef\nx\nabcdef\n")
        defer { rig.close() }
        let controller = try Self.controller(rig)
        let start = { (line: Int) in rig.start(ofLine: line) }
        controller.setSelection(LeoMultiSelection([LeoCaret(start(0) + 5), LeoCaret(start(2) + 5)]))

        rig.textView.doCommand(by: #selector(NSResponder.moveDown(_:)))
        #expect(Self.heads(controller.selection) == [start(1) + 2, start(3) + 1])

        rig.textView.doCommand(by: #selector(NSResponder.moveDown(_:)))
        #expect(Self.heads(controller.selection) == [start(2) + 5, start(4) + 5])
        #expect(Self.appKitRanges(rig) == Self.mirror(of: controller.selection))
    }

    // MARK: - Other views, reloads, folds

    @Test func editInGroupBShiftsCaretsInA() throws {
        let buffer = LeoEditorBuffer(text: Self.threeLines)
        let a = Self.rig(buffer: buffer)
        let b = Self.rig(buffer: buffer)
        defer { a.close(); b.close() }
        let controller = try Self.controller(a)
        controller.setSelection(Self.threeCarets)

        // B types two characters between A's first and second carets.
        b.textView.setSelectedRange(NSRange(location: 3, length: 0))
        b.textView.insertText("zz", replacementRange: NSRange(location: 3, length: 0))

        #expect(buffer.text == "aaazz\nbbb\nccc\n")
        #expect(Self.heads(controller.selection) == [1, 7, 11])
        #expect(controller.selection.primary.head == 11)
        #expect(Self.appKitRanges(a) == Self.mirror(of: controller.selection))

        // A's next keystroke lands at the moved carets.
        Self.type("x", in: a)
        #expect(buffer.text == "axaazz\nbxbb\ncxcc\n")
    }

    @Test func reloadCollapsesToOneCaret() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        let primary = LeoCaret(9)
        controller.setSelection(LeoMultiSelection([LeoCaret(1), LeoCaret(5), primary], primary: primary))

        // What a reload does: the buffer takes the disk's text, then each view clamps its caret.
        rig.buffer.reloadUndoably(to: "aaa\n")
        rig.textView.clampSelection()

        #expect(controller.selection.carets.count == 1)
        #expect(controller.selection.primary.head <= ("aaa\n" as NSString).length)
        #expect(Self.appKitRanges(rig) == [controller.selection.primary.range])
    }

    @Test func editTouchingFoldUnfoldsFirst() throws {
        let rig = Self.rig(Rig.numbered(20))
        defer { rig.close() }
        rig.stack.apply(LeoTextProjection([.hidden(lines: 5..<9, placeholder: "4 lines", presentation: .inline)]))
        #expect(!rig.stack.projection.hiddenRanges.isEmpty)
        let original = rig.buffer.text
        var textAtReveal: String?
        rig.stack.onRevealHidden = { _ in textAtReveal = rig.buffer.text }
        let controller = try Self.controller(rig)
        // One caret inside the folded body (where ⌘D or a column could put one).
        let inside = LeoCaret(rig.start(ofLine: 6))
        controller.setSelection(LeoMultiSelection([LeoCaret(rig.start(ofLine: 1)), inside, LeoCaret(rig.start(ofLine: 12))]))

        Self.type("x", in: rig)

        #expect(textAtReveal == original)
        #expect(rig.stack.projection.hiddenRanges.isEmpty)
        let lines = rig.buffer.text.components(separatedBy: "\n")
        #expect(lines[1] == "xline 1" && lines[6] == "xline 6" && lines[12] == "xline 12")
    }

    /// ⌘D onto a match inside a fold unfolds it (plan decision 3).
    @Test func nextOccurrenceIntoFoldUnfoldsIt() throws {
        let rig = Self.rig("key\nline\nline\nkey\nline\nend\n")
        defer { rig.close() }
        rig.stack.apply(LeoTextProjection([.hidden(lines: 2..<5, placeholder: "3 lines", presentation: .inline)]))
        let controller = try Self.controller(rig)
        controller.setSelection(LeoMultiSelection([LeoCaret(anchor: 0, head: 3)]))

        controller.selectNextOccurrence()

        let match = NSRange(location: rig.start(ofLine: 3), length: 3)
        #expect(controller.selection.carets.map(\.range) == [NSRange(location: 0, length: 3), match])
        #expect(rig.stack.projection.hiddenRanges.isEmpty)
    }

    // MARK: - Status, accessibility, transactions

    @Test func statusShowsThreeCursors() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() })
            let pane = LeoEditorPaneViewController(model: model)
            pane.loadViewIfNeeded()
            let file = LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", Self.threeLines))
            try await model.open(file)
            await leoWaitUntil { pane.shownDocumentID == file }
            let controller = try #require(pane.textView.multiCursor)

            controller.setSelection(Self.threeCarets)
            #expect(pane.statusBar.segmentTexts.contains("3 cursors"))

            controller.collapse()
            #expect(!pane.statusBar.segmentTexts.contains { $0.hasSuffix("cursors") })
        }
    }

    @Test func accessibilityReportsPrimaryAndAnnouncesCount() throws {
        let rig = Self.rig()
        defer { rig.close() }
        let controller = try Self.controller(rig)
        var announcements: [String] = []
        controller.announce = { announcements.append($0) }
        let primary = LeoCaret(anchor: 4, head: 6)
        controller.setSelection(LeoMultiSelection([LeoCaret(1), primary, LeoCaret(9)], primary: primary))

        #expect(rig.textView.accessibilitySelectedTextRange() == NSRange(location: 4, length: 2))
        #expect(rig.textView.accessibilityInsertionPointLineNumber() == rig.textView.accessibilityLine(for: 6))
        #expect(announcements == ["3 cursors"])

        rig.textView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(announcements == ["3 cursors", "1 cursor"])
    }

    /// Every batch edit, in every view of the buffer. (Undo and redo replay
    /// through NSTextView's own registration, as single-caret typing does.)
    @Test func everyStorageEditInsideTransaction() throws {
        let buffer = LeoEditorBuffer(text: Self.threeLines)
        let a = Self.rig(buffer: buffer)
        let b = Self.rig(buffer: buffer)
        defer { a.close(); b.close() }
        let controller = try Self.controller(a)
        controller.setSelection(Self.threeCarets)
        var outsideTransaction = 0
        var characterPasses = 0
        let stacks = [a.stack, b.stack]
        let observer = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: buffer.textStorage, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                guard buffer.textStorage.editedMask.contains(.editedCharacters) else { return }
                characterPasses += 1
                outsideTransaction += stacks.filter { !$0.contentStorage.hasEditingTransaction }.count
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        Self.type("x", in: a)
        a.textView.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        a.textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))

        #expect(characterPasses == 3)
        #expect(outsideTransaction == 0)
        #expect(buffer.text == "a\naa\nb\nbb\nc\ncc\n")
    }
}
