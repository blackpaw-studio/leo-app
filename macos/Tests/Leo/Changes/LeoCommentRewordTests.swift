import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A comment that is sent or deleted while its Edit box is open: the reword is not lost.
@MainActor
struct LeoCommentRewordTests {
    private typealias Fx = LeoChangesFixtures

    private func rig() async -> LeoChangesRig {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        return rig
    }

    @Test func aReviewSentWhileAnEditBoxIsOpenKeepsTheRewordedText() async throws {
        let rig = await rig()
        let comment = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "first"))
        let box = try #require(rig.model.editComposer(for: comment.id))
        rig.model.setComposerText(box.id, "reworded")

        await rig.model.sendReview()

        #expect(rig.sentTexts.first?.contains("first") == true, "the comment as it was when Send was pressed")
        // Nothing typed is lost: the reword is now a new draft box.
        #expect(rig.model.composers.map(\.text) == ["reworded"])
        #expect(rig.model.composers.map(\.kind) == [.new])
        #expect(rig.model.draftCount == 1)
        let item = try #require(rig.model.commentItems(for: "a.swift").placed.first)
        #expect(item.content == .composer(try #require(rig.model.composers.first)))
        // Add to Review on it makes a new pending comment.
        let reworded = try #require(rig.model.composers.first)
        #expect(rig.model.submitComposer(reworded.id))
        #expect(rig.model.draft.comments.map(\.body) == ["reworded"])
        #expect(rig.model.draft.comments.map(\.state) == [.pending])
    }

    @Test func aCommentDeletedElsewhereWhileItsEditBoxIsOpenBecomesADraftBox() async throws {
        let rig = await rig()
        let other = rig.makeModel()
        await other.open()
        let comment = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "first"))
        let box = try #require(rig.model.editComposer(for: comment.id))
        rig.model.setComposerText(box.id, "reworded")

        other.removeComment(comment.id)

        #expect(rig.model.composers.map(\.text) == ["reworded"])
        #expect(rig.model.composers.map(\.kind) == [.new])
        #expect(rig.model.draftCount == 1)
        #expect(rig.model.reviewBar.draftSuffix == "+ 1 draft")
    }

    @Test func anEditBoxLeftUnchangedLeavesNoDraftWhenSent() async throws {
        let rig = await rig()
        let comment = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "first"))
        _ = try #require(rig.model.editComposer(for: comment.id))

        await rig.model.sendReview()

        #expect(rig.sentTexts.count == 1)
        #expect(rig.model.composers.isEmpty, "the words already went to the agent")
        #expect(rig.model.draftCount == 0)
        #expect(rig.model.draft.comments.isEmpty)
    }

    @Test func anEditBoxLeftUnchangedOrBlankLeavesNoDraftWhenDeleted() async throws {
        let rig = await rig()
        let other = rig.makeModel()
        await other.open()
        let unchanged = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "first"))
        _ = try #require(rig.model.editComposer(for: unchanged.id))
        other.removeComment(unchanged.id)
        #expect(rig.model.draft.comments.isEmpty)

        let blank = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "second"))
        let box = try #require(rig.model.editComposer(for: blank.id))
        rig.model.setComposerText(box.id, "  \n")
        other.removeComment(blank.id)
        #expect(rig.model.draft.comments.isEmpty)
        #expect(rig.model.composers.isEmpty)
    }
}
