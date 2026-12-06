import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoCommentBoxTests {
    private typealias Fx = LeoChangesFixtures

    private func rig(_ files: [LeoChangedFile] = [Fx.loaded("a.swift")]) async -> LeoChangesRig {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set(files.map { Fx.listed($0.path) })
            for file in files { state.loaded[file.path] = file }
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        return rig
    }

    @Test func addToReviewAddsPending() async throws {
        let rig = await rig()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))
        rig.model.setComposerText(box.id, "Why uppercase?")

        #expect(rig.model.submitComposer(box.id))

        let comment = try #require(rig.model.draft.comments.first)
        #expect(rig.model.draft.comments.count == 1)
        #expect(comment.body == "Why uppercase?")
        #expect(comment.state == .pending)
        #expect(comment.lineText == "B")
        #expect(rig.model.composers.isEmpty)
        // It now shows as a card below its line, not as a box.
        #expect(rig.model.commentItems(for: "a.swift").placed.map(\.content) == [.card(comment)])
    }

    @Test func aBoxWithOnlyWhitespaceAddsNothingAndStaysOpen() async throws {
        let rig = await rig()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))
        rig.model.setComposerText(box.id, "  \n ")

        #expect(!rig.model.submitComposer(box.id))

        #expect(rig.model.pendingComments.isEmpty)
        #expect(rig.model.composers.map(\.id) == [box.id])
        #expect(rig.model.draftCount == 0)
    }

    @Test func cancelDropsDraft() async throws {
        let rig = await rig()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))
        rig.model.setComposerText(box.id, "half a thought")
        #expect(rig.model.draftCount == 1)

        rig.model.cancelComposer(box.id)

        #expect(rig.model.composers.isEmpty)
        #expect(rig.model.draftCount == 0)
        #expect(rig.model.draft.comments.isEmpty)
    }

    @Test func aCommentOnlyOpensOnALineTheDiffShows() async {
        // Line 1 is context of the hunk; with more unchanged lines than the hunk's context, the rest is not in it.
        let long = (1...20).map { "l\($0)" }
        var changed = long
        changed[9] = "L10"
        let rig = await rig([Fx.loaded("a.swift", old: long, new: changed)])

        #expect(rig.model.openComposer(path: "a.swift", side: .new, line: 10) != nil)
        #expect(rig.model.openComposer(path: "a.swift", side: .new, line: 1) == nil)
        #expect(rig.model.openComposer(path: "missing.swift", side: .new, line: 1) == nil)
    }

    @Test func openingTwiceOnTheSameLineReusesTheBox() async throws {
        let rig = await rig()
        let first = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))
        rig.model.setComposerText(first.id, "typed")

        let again = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))

        #expect(again.id == first.id)
        #expect(again.text == "typed")
        #expect(rig.model.composers.count == 1)
    }

    @Test func editAndDeletePending() async throws {
        let rig = await rig()
        let comment = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "first"))

        let box = try #require(rig.model.editComposer(for: comment.id))
        #expect(box.text == "first")
        // While it is reworded the card gives way to the box: one thing on the line, not two.
        #expect(rig.model.commentItems(for: "a.swift").placed.map(\.id) == [box.id])
        rig.model.setComposerText(box.id, "second")
        #expect(rig.model.draftCount == 0, "a reworded comment is not a new draft")
        #expect(rig.model.submitComposer(box.id))

        #expect(rig.model.draft.comments.map(\.body) == ["second"])
        #expect(rig.model.composers.isEmpty)

        rig.model.removeComment(comment.id)
        #expect(rig.model.draft.comments.isEmpty)
        #expect(rig.model.commentItems(for: "a.swift").isEmpty)
    }

    @Test func outdatedListedAtTop() async throws {
        let rig = await rig([Fx.loaded("a.swift", old: ["a", "b", "c"], new: ["a", "B", "c"])])
        let kept = try #require(rig.model.addComment(path: "a.swift", side: .old, line: 1, body: "kept"))
        let doomed = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "doomed"))
        #expect(rig.model.commentItems(for: "a.swift").outdated.isEmpty)

        // The agent reverts the line: "B" is gone from the new side.
        rig.source.update { $0.loaded["a.swift"] = Fx.loaded("a.swift", old: ["a", "b", "c"], new: ["a", "b", "c", "d"]) }
        await rig.model.refresh(.manual)

        let items = rig.model.commentItems(for: "a.swift")
        #expect(items.outdated.map(\.id) == [doomed.id])
        #expect(items.placed.map(\.id) == [kept.id])
        #expect(items.outdated.allSatisfy { $0.isOutdated })
    }

    @Test func aBoxFollowsItsLineWhenTheDiffMoves() async throws {
        let rig = await rig()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))

        let moved = (0..<10).map { "x\($0)" }
        rig.source.update { $0.loaded["a.swift"] = Fx.loaded("a.swift", old: moved + ["a", "b", "c"], new: moved + ["a", "B", "c"]) }
        await rig.model.refresh(.manual)

        let item = try #require(rig.model.commentItems(for: "a.swift").placed.first)
        #expect(item.id == box.id)
        #expect(item.line == 12)
    }

    @Test func deletedFileKeepsOpenBox() async throws {
        let rig = await rig()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))
        rig.model.setComposerText(box.id, "still typing")

        // The agent deletes the file: it leaves the change set.
        rig.source.update { $0.lists[.allChanges] = Fx.set([]) }
        await rig.model.refresh(.manual)

        #expect(rig.model.composers.map(\.id) == [box.id])
        #expect(rig.model.composers.first?.text == "still typing")
        #expect(rig.model.commentItems(for: "a.swift").outdated.map(\.id) == [box.id])
        // Adding it still works, and the comment carries the line it was written on.
        #expect(rig.model.submitComposer(box.id))
        let comment = try #require(rig.model.draft.comments.first)
        #expect(comment.lineText == "B")
        #expect(comment.isOutdated)
    }

    // MARK: A box is a draft comment in the shared review

    @Test func aBoxTextSurvivesClosingAndReopeningTheTab() async throws {
        let rig = await rig()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))
        rig.model.setComposerText(box.id, "half a thought")

        // The tab closes and opens again (a new model on the same review), and the app restarts (a new review from disk).
        let again = rig.makeModel()
        await again.open()
        #expect(again.composers.map(\.text) == ["half a thought"])
        #expect(again.commentItems(for: "a.swift").placed.map(\.id) == [box.id])

        let relaunched = rig.makeReopenedModel()
        await relaunched.open()
        #expect(relaunched.composers.map(\.text) == ["half a thought"])
        #expect(relaunched.draftCount == 1)
        #expect(relaunched.reviewBar.draftSuffix == "+ 1 draft")
    }

    @Test func twoWindowsOnOneReviewAgreeOnComments() async throws {
        let rig = await rig()
        let other = rig.makeModel()
        await other.open()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))
        rig.model.setComposerText(box.id, "typed here")

        #expect(other.draftCount == 1)
        #expect(other.reviewBar.draftSuffix == "+ 1 draft")
        #expect(other.reviewBar.summary == rig.model.reviewBar.summary)

        #expect(rig.model.submitComposer(box.id))
        #expect(other.draftCount == 0)
        #expect(other.composers.isEmpty)
        #expect(other.reviewBar.summary == "1 comment")
        #expect(other.draft.comments.map(\.state) == [.pending])

        let second = try #require(other.openComposer(path: "a.swift", side: .new, line: 2))
        other.setComposerText(second.id, "never mind")
        rig.model.cancelComposer(second.id)
        #expect(other.draftCount == 0)
        #expect(other.draft.comments.map(\.state) == [.pending], "Cancel deletes the draft from the shared review")
    }

    @Test func addToReviewFlipsTheSameCommentFromDraftToPending() async throws {
        let rig = await rig()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))
        rig.model.setComposerText(box.id, "why?")
        #expect(rig.model.draft.comments.map(\.state) == [.draft])

        #expect(rig.model.submitComposer(box.id))

        #expect(rig.model.draft.comments.map(\.id) == [box.id])
        #expect(rig.model.draft.comments.map(\.state) == [.pending])
    }

    @Test func aDraftIsNotSentAndStaysAfterTheReviewGoes() async throws {
        let rig = await rig()
        let sent = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "send me"))
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .old, line: 1))
        rig.model.setComposerText(box.id, "keep me back")
        #expect(rig.model.reviewBar.summary == "1 comment")

        await rig.model.sendReview()

        #expect(rig.sentTexts.count == 1)
        #expect(rig.sentTexts[0].contains("send me"))
        #expect(!rig.sentTexts[0].contains("keep me back"))
        #expect(rig.model.draft.comments.map(\.id) == [box.id])
        #expect(rig.model.composers.map(\.text) == ["keep me back"])
        _ = sent
    }

    @Test func aBoxWithNothingTypedDoesNotKeepTheDraftFileAlive() async throws {
        let rig = await rig()
        _ = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 2))

        let relaunched = rig.makeReopenedModel()

        #expect(relaunched.composers.isEmpty, "an empty box is not worth restoring")
    }
}
