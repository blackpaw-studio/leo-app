import Foundation
import Testing
@testable import LeoKit

/// Applies a batch the way the text view does: last-to-first on a copy.
private func apply(_ batch: LeoMultiEditBatch, to text: String) -> String {
    let mutable = NSMutableString(string: text)
    batch.edits.forEach { mutable.replaceCharacters(in: $0.range, with: $0.replacement) }
    return mutable as String
}

private func carets(_ locations: Int...) -> LeoMultiSelection {
    LeoMultiSelection(locations.map { LeoCaret($0) })
}

private func ranges(_ selection: LeoMultiSelection) -> [NSRange] { selection.carets.map(\.range) }

@Suite struct LeoMultiSelectionTests {
    // MARK: Merging

    @Test func overlappingResultsMerge() {
        let selection = LeoMultiSelection([
            LeoCaret(anchor: 0, head: 4), LeoCaret(anchor: 2, head: 6), LeoCaret(6), LeoCaret(9), LeoCaret(9),
        ])
        #expect(selection.carets == [LeoCaret(anchor: 0, head: 6), LeoCaret(9)])
    }

    @Test func adjacentSelectionsStayApartAndPrimaryKeepsItsOwn() {
        let second = LeoCaret(anchor: 6, head: 3)
        let selection = LeoMultiSelection([LeoCaret(anchor: 0, head: 3), second], primary: second)
        #expect(selection.carets.count == 2)
        #expect(selection.primary == second)
    }

    // MARK: Edits

    @Test func batchIsLastToFirst() throws {
        let text = "ab\ncd\nef"
        let batch = try #require(carets(0, 3, 6).edit(.insert("X"), in: text as NSString))
        #expect(apply(batch, to: text) == "Xab\nXcd\nXef")
        #expect(batch.selectionAfter.carets == [LeoCaret(1), LeoCaret(5), LeoCaret(9)])
        #expect(batch.edits.map(\.range.location) == [6, 3, 0])
    }

    @Test func replacingSelectionsShiftsLaterCaretsByEachDelta() throws {
        let text = "foo bar foo"
        let selection = LeoMultiSelection([LeoCaret(anchor: 0, head: 3), LeoCaret(anchor: 8, head: 11)])
        let batch = try #require(selection.edit(.insert("quux"), in: text as NSString))
        #expect(apply(batch, to: text) == "quux bar quux")
        #expect(batch.selectionAfter.carets == [LeoCaret(4), LeoCaret(13)])
    }

    @Test func deleteBackwardAtLineStartJoinsPerCaret() throws {
        let text = "ab\ncd\nef"
        let batch = try #require(carets(3, 6).edit(.deleteBackward, in: text as NSString))
        #expect(apply(batch, to: text) == "abcdef")
        #expect(batch.selectionAfter.carets == [LeoCaret(2), LeoCaret(4)])
    }

    @Test func deleteBackwardSkipsCaretAtStartAndRemovesWholeGraphemes() throws {
        let text = "a👍🏽b\nc"
        let ns = text as NSString
        let afterEmoji = ns.range(of: "b").location
        let batch = try #require(carets(0, afterEmoji, ns.length).edit(.deleteBackward, in: ns))
        #expect(apply(batch, to: text) == "ab\n")
        #expect(batch.selectionAfter.carets == [LeoCaret(0), LeoCaret(1), LeoCaret(3)])
    }

    @Test func deleteForwardRemovesCRLFAsOneCharacter() throws {
        let text = "a\r\nb"
        let batch = try #require(carets(1).edit(.deleteForward, in: text as NSString))
        #expect(apply(batch, to: text) == "ab")
    }

    @Test func deleteBackwardRemovesCRLFAsOneCharacter() throws {
        let text = "a\r\nb"
        let batch = try #require(carets(3).edit(.deleteBackward, in: text as NSString))
        #expect(apply(batch, to: text) == "ab")
        #expect(batch.selectionAfter.carets == [LeoCaret(1)])
    }

    @Test func deleteWithNothingToDeleteIsNoEdit() {
        #expect(carets(0).edit(.deleteBackward, in: "abc") == nil)
        #expect(carets(3).edit(.deleteForward, in: "abc") == nil)
        #expect(carets(1).edit(.insert(""), in: "abc") == nil)
    }

    @Test func caretsThatCollideAfterDeleteMerge() throws {
        let batch = try #require(carets(1, 2).edit(.deleteBackward, in: "abc"))
        #expect(apply(batch, to: "abc") == "c")
        #expect(batch.selectionAfter.carets == [LeoCaret(0)])
    }

    @Test func caretsInsideOneGraphemeDeleteItOnce() throws {
        let text = "a👍b"
        let batch = try #require(carets(2, 3).edit(.deleteBackward, in: text as NSString))
        #expect(apply(batch, to: text) == "ab")
        #expect(batch.selectionAfter.carets == [LeoCaret(1)])
    }

    @Test func partlyOverlappingDeletesExtendOneEditAndLeaveNoHalfCluster() throws {
        // The selection ends inside the emoji's surrogate pair; the caret after
        // the emoji reaches back over the whole emoji.
        let emoji = "a👍b"
        let emojiBatch = try #require(LeoMultiSelection([LeoCaret(anchor: 0, head: 2), LeoCaret(3)])
            .edit(.deleteBackward, in: emoji as NSString))
        #expect(apply(emojiBatch, to: emoji) == "b")
        #expect(emojiBatch.edits.count == 1)
        #expect(emojiBatch.selectionAfter.carets == [LeoCaret(0)])
        // The same with CRLF: the selection ends between the CR and the LF.
        let crlf = "a\r\nb"
        let crlfBatch = try #require(LeoMultiSelection([LeoCaret(anchor: 0, head: 2), LeoCaret(3)])
            .edit(.deleteBackward, in: crlf as NSString))
        #expect(apply(crlfBatch, to: crlf) == "b")
    }

    @Test func caretsAfterAnExtendedDeleteShiftByTheWholeRemoval() throws {
        let text = "a👍b c"
        let selection = LeoMultiSelection([LeoCaret(anchor: 0, head: 2), LeoCaret(3), LeoCaret(5)])
        let batch = try #require(selection.edit(.deleteBackward, in: text as NSString))
        #expect(apply(batch, to: text) == "bc")
        #expect(batch.selectionAfter.carets == [LeoCaret(0), LeoCaret(1)])
    }

    @Test func primaryFollowsItsCaretThroughAnEdit() throws {
        let selection = LeoMultiSelection([LeoCaret(0), LeoCaret(3), LeoCaret(6)], primary: LeoCaret(3))
        let batch = try #require(selection.edit(.insert("XY"), in: "ab\ncd\nef" as NSString))
        #expect(batch.selectionAfter.primary == LeoCaret(7), "3 plus both insertions before it")
    }

    @Test func twoHundredCaretInsertIsOneBatchOfTwoHundredEdits() throws {
        let text = String(repeating: "let foo = 1\n", count: 200)
        let selection = LeoMultiSelection((0..<200).map { LeoCaret($0 * 12 + 4) })
        let batch = try #require(selection.edit(.insert("x"), in: text as NSString))
        #expect(batch.edits.count == 200)
        #expect(apply(batch, to: text).components(separatedBy: "let xfoo").count == 201)
    }

    // MARK: Movement

    @Test func movesAtLineEndsClamp() {
        let text = "ab\ncd" as NSString
        let selection = LeoMultiSelection([LeoCaret(1), LeoCaret(2)], primary: LeoCaret(1))
        let moved = selection.moving(.lineEnd, extending: false, using: LeoLogicalCaretNavigator(text: text))
        #expect(moved.carets == [LeoCaret(2)])
        #expect(moved.primary == LeoCaret(2))
        let right = carets(5).moving(.right, extending: false, using: LeoLogicalCaretNavigator(text: text))
        #expect(right.carets == [LeoCaret(5)])
    }

    @Test func lineEndStopsBeforeCRLF() {
        let text = "ab\r\ncd" as NSString
        let moved = carets(0).moving(.lineEnd, extending: false, using: LeoLogicalCaretNavigator(text: text))
        #expect(moved.carets == [LeoCaret(2)])
    }

    @Test func shiftArrowExtendsEachCaretFromItsAnchor() {
        let navigator = LeoLogicalCaretNavigator(text: "abc\ndef" as NSString)
        let moved = carets(1, 5).moving(.right, extending: true, using: navigator)
        #expect(moved.carets == [LeoCaret(anchor: 1, head: 2), LeoCaret(anchor: 5, head: 6)])
        let back = moved.moving(.left, extending: false, using: navigator)
        #expect(back.carets == [LeoCaret(1), LeoCaret(5)])
    }

    @Test func wordMovesSkipPunctuation() {
        let navigator = LeoLogicalCaretNavigator(text: "foo.bar baz" as NSString)
        #expect(carets(0).moving(.wordRight, extending: false, using: navigator).primary.head == 3)
        #expect(carets(11).moving(.wordLeft, extending: false, using: navigator).primary.head == 8)
    }

    @Test func downKeepsGoalColumnAcrossShortLine() {
        let navigator = LeoLogicalCaretNavigator(text: "abcdef\nab\nabcdef" as NSString)
        let once = carets(4).moving(.down, extending: false, using: navigator)
        #expect(once.primary.head == 9, "clamps to the short line's end")
        #expect(once.primary.goalX == 4)
        let twice = once.moving(.down, extending: false, using: navigator)
        #expect(twice.primary.head == 14, "back at column 4")
        let sideways = twice.moving(.left, extending: false, using: navigator)
        #expect(sideways.primary.goalX == nil)
    }

    @Test func goalColumnIsVisualAcrossTabs() {
        let navigator = LeoLogicalCaretNavigator(text: "\tabcd\nxxxxxxxx" as NSString, tabWidth: 4)
        let moved = carets(3).moving(.down, extending: false, using: navigator)
        #expect(moved.primary.head == 6 + 6, "after the tab and 2 chars is visual column 6")
    }

    @Test func verticalMoveAtDocumentEdgesGoesToItsEnds() {
        let navigator = LeoLogicalCaretNavigator(text: "abc\ndef" as NSString)
        #expect(carets(2).moving(.up, extending: false, using: navigator).primary.head == 0)
        #expect(carets(5).moving(.down, extending: false, using: navigator).primary.head == 7)
    }

    @Test func movingMergesCaretsThatCollide() {
        let navigator = LeoLogicalCaretNavigator(text: "abc" as NSString)
        #expect(carets(0, 1).moving(.left, extending: false, using: navigator).carets == [LeoCaret(0)])
    }

    // MARK: Gestures

    @Test func nextOccurrenceSelectsWordThenWrapsSkippingSelected() {
        let text = "foo bar foo baz foo" as NSString
        var selection = LeoMultiSelection(caretAt: 9)
        selection = selection.addingNextOccurrence(in: text)
        #expect(selection.carets == [LeoCaret(anchor: 8, head: 11)])
        selection = selection.addingNextOccurrence(in: text)
        #expect(ranges(selection) == [NSRange(location: 8, length: 3), NSRange(location: 16, length: 3)])
        selection = selection.addingNextOccurrence(in: text)
        #expect(selection.carets.map(\.lower) == [0, 8, 16])
        #expect(selection.addingNextOccurrence(in: text) == selection)
    }

    @Test func newestOccurrenceBecomesPrimary() {
        let text = "foo bar foo baz foo" as NSString
        let selection = LeoMultiSelection(caretAt: 1).addingNextOccurrence(in: text).addingNextOccurrence(in: text)
        #expect(selection.primary.lower == 8)
        #expect(selection.addingNextOccurrence(in: text).primary.lower == 16)
    }

    @Test func nextOccurrenceFromCaretMatchesWholeWordsOnly() {
        let text = "if i print(i) { i }" as NSString
        var selection = LeoMultiSelection(caretAt: 4).addingNextOccurrence(in: text)
        #expect(ranges(selection) == [NSRange(location: 3, length: 1)])
        selection = selection.addingNextOccurrence(in: text)
        #expect(selection.carets.map(\.lower) == [3, 11], "skips the i in if and print")
        selection = selection.addingNextOccurrence(in: text)
        #expect(selection.carets.map(\.lower) == [3, 11, 16])
        #expect(selection.addingNextOccurrence(in: text) == selection)
    }

    @Test func nextOccurrenceFromSelectionMatchesSubstring() {
        let text = "if i print(i)" as NSString
        let selection = LeoMultiSelection([LeoCaret(anchor: 3, head: 4)]).addingNextOccurrence(in: text)
        #expect(selection.carets.map(\.lower) == [3, 7], "the i inside print counts")
        #expect(selection.addingNextOccurrence(in: text).carets.map(\.lower) == [3, 7, 11])
    }

    @Test func nextOccurrenceIsCaseSensitive() {
        let text = "Foo foo FOO Foo" as NSString
        let selection = LeoMultiSelection([LeoCaret(anchor: 0, head: 3)]).addingNextOccurrence(in: text)
        #expect(selection.carets.map(\.lower) == [0, 12])
        let word = LeoMultiSelection(caretAt: 5).addingNextOccurrence(in: text).addingNextOccurrence(in: text)
        #expect(word.carets.map(\.lower) == [4], "foo matches only foo, as a word")
    }

    @Test func movingEndsTheWholeWordSequence() {
        let text = "i if i" as NSString
        let started = LeoMultiSelection(caretAt: 0).addingNextOccurrence(in: text)
        let reselected = LeoMultiSelection(started.carets)
        #expect(reselected.addingNextOccurrence(in: text).carets.map(\.lower) == [0, 2], "a fresh selection matches substrings")
    }

    @Test func nextOccurrenceSkipsMatchesInsideAnExistingSelection() {
        // "foo foo foo foo": ⌥-dragged selection over the middle two, foo selected first.
        let text = "foo foo foo foo" as NSString
        let selection = LeoMultiSelection(
            [LeoCaret(anchor: 4, head: 11), LeoCaret(anchor: 0, head: 3)], primary: LeoCaret(anchor: 0, head: 3)
        ).addingNextOccurrence(in: text)
        #expect(ranges(selection) == [NSRange(location: 0, length: 3), NSRange(location: 4, length: 7), NSRange(location: 12, length: 3)])
        #expect(selection.primary.lower == 12)
        #expect(selection.addingNextOccurrence(in: text) == selection, "everything is covered, so it stops")
    }

    @Test func nextOccurrenceKeepsProgressingAfterOptionClicks() {
        let text = "ab ab ab ab" as NSString
        var selection = LeoMultiSelection([LeoCaret(anchor: 0, head: 2)])
        selection = selection.togglingCaret(at: 6) // inside the second ab
        selection = selection.addingNextOccurrence(in: text)
        for _ in 0..<5 { selection = selection.addingNextOccurrence(in: text) }
        #expect(selection.carets.filter { !$0.isEmpty }.map(\.lower) == [0, 3, 6, 9])
    }

    @Test func nextOccurrenceOnNoWordChangesNothing() {
        let selection = LeoMultiSelection(caretAt: 2)
        #expect(selection.addingNextOccurrence(in: "a  b" as NSString) == selection)
    }

    @Test func addAboveAtFirstLineIsNoOp() {
        let navigator = LeoLogicalCaretNavigator(text: "abc\ndef\nghi" as NSString)
        let first = carets(2)
        #expect(first.addingCaret(.above, using: navigator) == first)
        let last = carets(10)
        #expect(last.addingCaret(.below, using: navigator) == last)
    }

    @Test func addBelowUsesLastCaretAndGoalColumn() {
        let navigator = LeoLogicalCaretNavigator(text: "abcdef\nab\nabcdef" as NSString)
        let below = carets(4).addingCaret(.below, using: navigator)
        #expect(below.carets.map(\.head) == [4, 9])
        #expect(below.primary.head == 9)
        let again = below.addingCaret(.below, using: navigator)
        #expect(again.carets.map(\.head) == [4, 9, 14], "the goal column survives the short line")
        #expect(again.addingCaret(.above, using: navigator).carets.map(\.head) == [4, 9, 14], "first caret is on line 0")
    }

    @Test func toggleNeverRemovesLastCaret() {
        let added = carets(2).togglingCaret(at: 5)
        #expect(added.carets == [LeoCaret(2), LeoCaret(5)] && added.primary == LeoCaret(5))
        let removed = added.togglingCaret(at: 5)
        #expect(removed.carets == [LeoCaret(2)])
        #expect(removed.togglingCaret(at: 2).carets == [LeoCaret(2)])
    }

    @Test func collapseKeepsPrimary() {
        let selection = LeoMultiSelection([LeoCaret(1), LeoCaret(5), LeoCaret(9)], primary: LeoCaret(5))
        #expect(selection.collapsed().carets == [LeoCaret(5)])
        #expect(!selection.collapsed().isMulti)
    }

    // MARK: Column selection

    private func column(_ text: String, _ from: (Int, Int), _ to: (Int, Int), tabWidth: Int = 4) -> LeoMultiSelection {
        let ns = text as NSString
        return LeoMultiSelection.column(
            from: LeoColumnPoint(line: from.0, column: from.1), to: LeoColumnPoint(line: to.0, column: to.1),
            in: ns, lines: LeoLineIndex(text), tabWidth: tabWidth
        )
    }

    @Test func columnOverShortLinesPutsCaretAtEnd() {
        let selection = column("abcdef\nab\nabcdef", (0, 3), (2, 5))
        #expect(ranges(selection) == [NSRange(location: 3, length: 2), NSRange(location: 9, length: 0), NSRange(location: 13, length: 2)])
        #expect(selection.primary.lower == 13)
    }

    @Test func columnUsesVisualColumnsWithTabs() {
        let selection = column("\tabcd\nxxxxabcd", (0, 4), (1, 6))
        #expect(ranges(selection) == [NSRange(location: 1, length: 2), NSRange(location: 6 + 4, length: 2)])
    }

    @Test func columnDraggedUpwardMakesFirstLinePrimaryAndNormalisesBadLines() {
        let selection = column("abc\ndef\nghi", (2, 1), (0, 2))
        #expect(selection.carets.count == 3)
        #expect(selection.primary.lower == 1)
        let clamped = column("abc\ndef", (0, 1), (9, 1))
        #expect(clamped.carets.count == 2)
    }

    @Test func columnIgnoresCRInCRLFLines() {
        let selection = column("ab\r\ncd", (0, 5), (1, 5))
        #expect(ranges(selection) == [NSRange(location: 2, length: 0), NSRange(location: 6, length: 0)])
    }
}
