import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoMergeSessionTests {
    private static let base = "1\n2\n3\n4\n5\n6\n7\n"

    /// Line 2 changed by mine only, 4 by both (conflict), 6 by theirs only.
    private func session() throws -> LeoMergeSession {
        try LeoMergeSession(
            base: Self.base,
            mine: "1\ntwo-mine\n3\nfour-mine\n5\n6\n7\n",
            theirs: "1\n2\n3\nfour-theirs\n5\nsix-theirs\n7\n")
    }

    /// Conflicts on lines 2, 4 and 8, kept apart by unchanged lines.
    private func threeConflicts() throws -> LeoMergeSession {
        try LeoMergeSession(
            base: "1\n2\n3\n4\n5\n6\n7\n8\n9\n",
            mine: "1\nm2\n3\nm4\n5\n6\n7\nm8\n9\n",
            theirs: "1\nt2\n3\nt4\n5\n6\n7\nt8\n9\n")
    }

    private func edit(in text: String, replacing target: String, with replacement: String) -> LeoLineEdit {
        let range = (text as NSString).range(of: target)
        return LeoLineEdit(range: range.location..<(range.location + range.length), replacement: replacement)
    }

    private func location(of target: String, in text: String) throws -> Int {
        let range = (text as NSString).range(of: target)
        try #require(range.location != NSNotFound)
        return range.location
    }

    private func conflictID(_ session: LeoMergeSession, _ index: Int = 0) throws -> LeoMergeResult.ConflictID {
        let ids = session.chunks.compactMap { chunk -> LeoMergeResult.ConflictID? in
            if case .conflict(let id) = chunk.kind { id } else { nil }
        }
        return try #require(ids.indices.contains(index) ? ids[index] : nil)
    }

    @Test func autoMergedChunksInResultWithoutInput() throws {
        let session = try session()
        #expect(session.text == "1\ntwo-mine\n3\nfour-mine\n5\nsix-theirs\n7\n")
        #expect(session.autoMergedCount == 2)
        #expect(session.unresolvedCount == 1)
        #expect(session.summary == "2 changes merged automatically · 1 conflict left")
    }

    @Test func arrowPicksSideAndFillsArrow() throws {
        var session = try session()
        let id = try conflictID(session)
        _ = session.choose(.theirs, for: id)
        #expect(session.text == "1\ntwo-mine\n3\nfour-theirs\n5\nsix-theirs\n7\n")
        #expect(session.resolutions[id] == .theirs)
        _ = session.choose(.mine, for: id)
        #expect(session.text == "1\ntwo-mine\n3\nfour-mine\n5\nsix-theirs\n7\n")
        #expect(session.resolutions[id] == .mine)
        #expect(session.unresolvedCount == 0)
    }

    @Test func arrowEditAppliedToTheOldTextGivesTheNewText() throws {
        var session = try session()
        let before = session.text
        let change = session.choose(.theirs, for: try conflictID(session))
        #expect((before as NSString).replacingCharacters(in: NSRange(change.edit.range), with: change.edit.replacement) == session.text)
        #expect((session.text as NSString).replacingCharacters(in: NSRange(change.inverse.range), with: change.inverse.replacement) == before)
    }

    @Test func arrowReplacementKeepsTheirsLineEndings() throws {
        var session = try LeoMergeSession(base: "1\n2\n3\n", mine: "1\nmine\n3\n", theirs: "1\r\ntheirs\r\n3\r\n")
        let id = try conflictID(session)
        #expect(session.text == "1\r\nmine\r\n3\r\n")
        _ = session.choose(.theirs, for: id)
        #expect(session.text == "1\r\ntheirs\r\n3\r\n")
        _ = session.choose(.mine, for: id)
        #expect(session.text == "1\r\nmine\r\n3\r\n")
        #expect(!session.text.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    }

    @Test func arrowAtTheEndFollowsTheSideThatSuppliedTheLastLine() throws {
        var session = try LeoMergeSession(base: "a\nb\n", mine: "a\nm\n", theirs: "a\nt")
        let id = try conflictID(session)
        _ = session.choose(.theirs, for: id)
        #expect(session.text == "a\nt")
        _ = session.choose(.mine, for: id)
        #expect(session.text == "a\nm\n")
    }

    @Test func editInsideConflictMarksEdited() throws {
        var session = try session()
        session.apply(edit(in: session.text, replacing: "four-mine", with: "four-custom"))
        #expect(session.resolutions[try conflictID(session)] == .edited)
        #expect(session.text == "1\ntwo-mine\n3\nfour-custom\n5\nsix-theirs\n7\n")
        #expect(session.canSave)
    }

    @Test func editOutsideLeavesUnresolved() throws {
        var session = try session()
        session.apply(edit(in: session.text, replacing: "six-theirs", with: "six-typed"))
        #expect(session.resolutions.isEmpty)
        #expect(!session.canSave)
    }

    @Test func saveDisabledUntilAllResolved() throws {
        var session = try session()
        #expect(!session.canSave)
        _ = session.choose(.mine, for: try conflictID(session))
        #expect(session.canSave)
    }

    @Test func canSaveFalseWhileAnyConflictUnchosen() throws {
        var session = try threeConflicts()
        _ = session.choose(.theirs, for: try conflictID(session, 0))
        #expect(!session.canSave)
        session.apply(edit(in: session.text, replacing: "m4", with: "mine-or-so"))
        #expect(!session.canSave)
        _ = session.choose(.mine, for: try conflictID(session, 2))
        #expect(session.canSave)
    }

    @Test func aMergeWithoutConflictsCanSave() throws {
        let session = try LeoMergeSession(base: "a\nb\nc\n", mine: "A\nb\nc\n", theirs: "a\nb\nC\n")
        #expect(session.canSave)
        #expect(session.text == "A\nb\nC\n")
        #expect(session.summary == "2 changes merged automatically · 0 conflicts left")
    }

    @Test func labelsPerChunk() throws {
        var session = try session()
        let labels = (0..<session.chunks.count).map { session.label(forChunk: $0) }
        #expect(labels == [
            nil,
            "yours · merged automatically",
            nil,
            "conflict 1 · not chosen yet, yours shown",
            nil,
            "agent's · merged automatically",
            nil,
        ])
        let id = try conflictID(session)
        _ = session.choose(.theirs, for: id)
        #expect(session.label(forChunk: 3) == "conflict 1 · agent's side chosen")
        _ = session.choose(.mine, for: id)
        #expect(session.label(forChunk: 3) == "conflict 1 · your side chosen")
        session.apply(edit(in: session.text, replacing: "four-mine", with: "x"))
        #expect(session.label(forChunk: 3) == "conflict 1 · edited")
    }

    @Test func identicalChangeIsLabelledAsSameOnBothSides() throws {
        let session = try LeoMergeSession(base: "a\nb\n", mine: "a\nX\n", theirs: "a\nX\n")
        #expect(session.label(forChunk: 1) == "same change on both sides · merged automatically")
        #expect(session.autoMergedCount == 1)
    }

    @Test func prevNextConflict() throws {
        var session = try threeConflicts()
        let conflictChunks = session.chunks.indices.filter { index in
            if case .conflict = session.chunks[index].kind { true } else { false }
        }
        try #require(conflictChunks.count == 3)
        #expect(session.focusedConflictChunk == conflictChunks[0])
        session.selectNextConflict()
        #expect(session.focusedConflictChunk == conflictChunks[1])
        session.selectNextConflict()
        #expect(session.focusedConflictChunk == conflictChunks[2])
        session.selectNextConflict()
        #expect(session.focusedConflictChunk == conflictChunks[0])
        session.selectPreviousConflict()
        #expect(session.focusedConflictChunk == conflictChunks[2])
        session.selectPreviousConflict()
        #expect(session.focusedConflictChunk == conflictChunks[1])
    }

    @Test func noConflictMeansNoFocus() throws {
        var session = try LeoMergeSession(base: "a\n", mine: "b\n", theirs: "a\n")
        session.selectNextConflict()
        #expect(session.focusedConflictChunk == nil)
    }

    @Test func updateRecomputesAndDiscardsEdits() throws {
        var session = try session()
        _ = session.choose(.theirs, for: try conflictID(session))
        session.apply(edit(in: session.text, replacing: "two-mine", with: "typed"))
        try session.update(theirs: "1\n2\n3\nfour-newer\n5\n6\n7\n")
        #expect(session.text == "1\ntwo-mine\n3\nfour-mine\n5\n6\n7\n")
        #expect(session.resolutions.isEmpty)
        #expect(!session.canSave)
        #expect(session.summary == "1 change merged automatically · 1 conflict left")
        _ = session.choose(.theirs, for: try conflictID(session))
        #expect(session.text == "1\ntwo-mine\n3\nfour-newer\n5\n6\n7\n")
    }

    @Test func tooLargeIsOneWholeFileConflict() throws {
        let session = try LeoMergeSession(base: "a\nb\nc\n", mine: "x\ny\nz\n", theirs: "p\nq\nr\n", maxEditDistance: 1)
        #expect(session.chunks.count == 1)
        #expect(session.summary == "0 changes merged automatically · 1 conflict left")
        #expect(session.text == "x\ny\nz\n")
        #expect(!session.canSave)
    }

    @Test func anEditSpanningTwoChunksMarksBothEditedAndKeepsTheRestTracked() throws {
        var session = try threeConflicts()
        // From inside "m2" through inside "m4": covers conflict 1, unchanged "3", conflict 2.
        let start = try location(of: "m2", in: session.text) + 1
        let end = try location(of: "m4", in: session.text) + 1
        session.apply(LeoLineEdit(range: start..<end, replacement: "-spanned-"))
        #expect(session.resolutions[try conflictID(session, 0)] == .edited)
        #expect(session.resolutions[try conflictID(session, 1)] == .edited)
        #expect(session.resolutions[try conflictID(session, 2)] == nil)
        #expect(session.text == "1\nm-spanned-4\n5\n6\n7\nm8\n9\n")
        _ = session.choose(.theirs, for: try conflictID(session, 2))
        #expect(session.text == "1\nm-spanned-4\n5\n6\n7\nt8\n9\n")
    }

    @Test func anEditTouchingOneConflictAndAnUnchangedLineMarksOnlyTheConflict() throws {
        var session = try threeConflicts()
        // From inside "m2" through the start of "3".
        let start = try location(of: "m2", in: session.text) + 1
        let end = try location(of: "3", in: session.text) + 1
        session.apply(LeoLineEdit(range: start..<end, replacement: "Z"))
        #expect(session.resolutions[try conflictID(session, 0)] == .edited)
        #expect(session.resolutions[try conflictID(session, 1)] == nil)
    }

    @Test func arrowStillWorksAfterEditsInsideAndAboveTheChunk() throws {
        var session = try threeConflicts()
        // Grow conflict 1 by two lines, then take theirs on conflict 2 and conflict 1.
        session.apply(edit(in: session.text, replacing: "m2", with: "m2\nextra a\nextra b"))
        _ = session.choose(.theirs, for: try conflictID(session, 1))
        #expect(session.text == "1\nm2\nextra a\nextra b\n3\nt4\n5\n6\n7\nm8\n9\n")
        _ = session.choose(.theirs, for: try conflictID(session, 0))
        #expect(session.text == "1\nt2\n3\nt4\n5\n6\n7\nm8\n9\n")
        #expect(session.resolutions[try conflictID(session, 0)] == .theirs)
    }

    @Test func chunkExtentsStayContiguousAndOrderedAcrossEdits() throws {
        var session = try threeConflicts()
        session.apply(edit(in: session.text, replacing: "m2\n3\nm4", with: ""))
        session.apply(edit(in: session.text, replacing: "6", with: "6\n6b\n6c"))
        let results = session.extents.map(\.result)
        #expect(results.first?.lowerBound == 0)
        #expect(zip(results, results.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        #expect(results.last?.upperBound == session.text.split(separator: "\n", omittingEmptySubsequences: false).count - 1)
    }

    @Test func extentsAlignTheSidesToTheirOwnLines() throws {
        let session = try session()
        let extents = session.extents
        #expect(extents.count == session.chunks.count)
        #expect(extents.last?.theirs.upperBound == 7)
        #expect(extents.last?.mine.upperBound == 7)
        #expect(extents.last?.result.upperBound == 7)
    }

    // MARK: - Boundaries after an arrow shrinks or grows a chunk

    @Test func arrowThatShrinksAChunkKeepsLaterBoundaries() throws {
        var session = try LeoMergeSession(base: "a\nb\nz\n", mine: "a\nm1\nm2\nm3\nz\n", theirs: "a\nt\nz\n")
        let id = try conflictID(session)
        session.choose(.theirs, for: id)
        #expect(session.text == "a\nt\nz\n")
        #expect(session.extents.map(\.result) == [0..<1, 1..<2, 2..<3])
        session.choose(.mine, for: id)
        #expect(session.text == "a\nm1\nm2\nm3\nz\n")
        #expect(session.extents.map(\.result) == [0..<1, 1..<4, 4..<5])
        #expect(session.canSave)
    }

    /// Chunks of different sizes, one empty on a side, so every arrow moves boundaries.
    private func unevenSession() throws -> LeoMergeSession {
        try LeoMergeSession(
            base: "a\nX\nb\nY\nc\nZ\nd\n",
            mine: "a\nm1\nm2\nm3\nb\nc\nm5\nd\n",
            theirs: "a\nt1\nb\nT1\nT2\nc\nt5a\nt5b\nt5c\nd\n")
    }

    @Test func anySequenceOfArrowsKeepsExtentsContiguousAndTheResultTheMerge() throws {
        let start = try unevenSession()
        let reference = try LeoThreeWayMerge.merge(base: start.base, mine: start.mine, theirs: start.theirs)
        let moves = start.conflicts.flatMap { id in [LeoMergeSession.Side.mine, .theirs].map { (id, $0) } }
        #expect(moves.count == 6)
        var sequences: [[(LeoMergeResult.ConflictID, LeoMergeSession.Side)]] = [[]]
        for _ in 0..<4 { sequences = sequences.flatMap { prefix in [prefix] + moves.map { prefix + [$0] } } }
        var checked = Set<String>()
        for sequence in sequences where checked.insert(sequence.map { "\($0.0.index)\($0.1)" }.joined()).inserted {
            var session = start
            for (id, side) in sequence {
                session.choose(side, for: id)
                let choices = session.resolutions.compactMapValues { resolution -> LeoMergeResult.Choice? in
                    switch resolution {
                    case .mine: .mine
                    case .theirs: .theirs
                    case .edited: nil
                    }
                }
                #expect(session.text == reference.text(choosing: choices))
                let results = session.extents.map(\.result)
                #expect(results.first?.lowerBound == 0)
                #expect(zip(results, results.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
                #expect(results.last?.upperBound == session.text.split(separator: "\n", omittingEmptySubsequences: false).count - 1)
            }
        }
        #expect(checked.count > 1000)
    }

    // MARK: - Undo and redo of an arrow, as the view does them

    /// The view's Result buffer: applies the session's edits as plain text.
    private struct FakeBuffer {
        var text: String

        mutating func apply(_ edit: LeoLineEdit) {
            text = (text as NSString).replacingCharacters(in: NSRange(edit.range), with: edit.replacement)
        }
    }

    private func undoneArrow(_ session: inout LeoMergeSession, buffer: inout FakeBuffer, _ change: LeoMergeSession.ArrowChange) {
        buffer.apply(change.inverse)
        session.undo(change)
    }

    @Test(arguments: [
        ("a\nb\nz\n", "a\nB\nz\n", "a\nT\nz\n"),  // normal chunk
        ("a\nb\nz\n", "a\nz\n", "a\nT\nz\n"),  // empty on mine's side
        ("a\nb\nz\n", "a\nB\nz\n", "a\nz\n"),  // empty on theirs' side
    ])
    func chooseUndoChooseAgain(base: String, mine: String, theirs: String) throws {
        var session = try LeoMergeSession(base: base, mine: mine, theirs: theirs)
        var buffer = FakeBuffer(text: session.text)
        let initial = session.text
        let id = try conflictID(session)

        let change = session.choose(.theirs, for: id)
        buffer.apply(change.edit)
        #expect(buffer.text == session.text)
        undoneArrow(&session, buffer: &buffer, change)
        #expect(buffer.text == initial)
        #expect(session.text == initial)
        #expect(!session.canSave)
        #expect(session.resolutions[id] == nil)
        #expect(session.label(forChunk: session.chunks.firstIndex { $0.kind == .conflict(id) }!) == "conflict 1 · not chosen yet, yours shown")

        let again = session.choose(.theirs, for: id)
        buffer.apply(again.edit)
        #expect(buffer.text == session.text)
        #expect(session.canSave)
        #expect(session.resolutions[id] == .theirs)
        let reference = try LeoThreeWayMerge.merge(base: base, mine: mine, theirs: theirs)
        #expect(session.text == reference.text(choosing: [id: .theirs]))
    }

    @Test(arguments: [
        ("a\nb\nz\n", "a\nB\nz\n", "a\nT\nz\n"),
        ("a\nb\nz\n", "a\nz\n", "a\nT\nz\n"),
        ("a\nb\nz\n", "a\nB\nz\n", "a\nz\n"),
    ])
    func chooseUndoRedo(base: String, mine: String, theirs: String) throws {
        var session = try LeoMergeSession(base: base, mine: mine, theirs: theirs)
        var buffer = FakeBuffer(text: session.text)
        let id = try conflictID(session)
        let change = session.choose(.theirs, for: id)
        buffer.apply(change.edit)
        let chosenText = session.text
        undoneArrow(&session, buffer: &buffer, change)
        #expect(!session.canSave)

        buffer.apply(change.edit)
        session.redo(change)
        #expect(buffer.text == chosenText)
        #expect(session.text == chosenText)
        #expect(session.canSave)
        #expect(session.resolutions[id] == .theirs)
        #expect(session.extents.map(\.result) == change.after.extents.map(\.result))
    }

    @Test func undoingAnArrowAfterAnEarlierEditedConflictKeepsThatEdit() throws {
        var session = try threeConflicts()
        var buffer = FakeBuffer(text: session.text)
        let typed = edit(in: session.text, replacing: "m2", with: "typed")
        session.apply(typed)
        buffer.apply(typed)
        let change = session.choose(.theirs, for: try conflictID(session, 2))
        buffer.apply(change.edit)
        undoneArrow(&session, buffer: &buffer, change)
        #expect(session.resolutions[try conflictID(session, 0)] == .edited)
        #expect(session.resolutions[try conflictID(session, 2)] == nil)
        #expect(session.text == buffer.text)
        #expect(!session.canSave)
    }
}
