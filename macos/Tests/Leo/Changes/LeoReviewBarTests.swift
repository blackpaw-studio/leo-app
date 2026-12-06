import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoReviewBarTests {
    private typealias Fx = LeoChangesFixtures

    private func rig(comments: Int = 2) async throws -> LeoChangesRig {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        for index in 0..<comments {
            _ = try #require(rig.model.addComment(path: "a.swift", side: index.isMultiple(of: 2) ? .new : .old, line: 2, body: "note \(index)"))
        }
        return rig
    }

    @Test func countsCommentsAndDraft() async throws {
        let rig = try await rig()
        #expect(rig.model.reviewBar.summary == "2 comments")
        #expect(rig.model.reviewBar.draftSuffix == nil)

        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 1))
        rig.model.setComposerText(box.id, "not added yet")

        #expect(rig.model.reviewBar.summary == "2 comments")
        #expect(rig.model.reviewBar.draftSuffix == "+ 1 draft")
        #expect(rig.model.reviewBar.sendTitle == "Send Review to alfred")
        #expect(rig.model.reviewBar.isVisible)

        let one = try await self.rig(comments: 1)
        #expect(one.model.reviewBar.summary == "1 comment")
    }

    @Test func theBarIsHiddenWithNothingToSay() async throws {
        let rig = try await rig(comments: 0)
        #expect(!rig.model.reviewBar.isVisible)
        #expect(!rig.model.reviewBar.isSendEnabled)
    }

    @Test func discardAsksFirst() async throws {
        let rig = try await rig()
        rig.model.setNote("overall")
        var asked: [String] = []

        let declined = await rig.model.discardReview { prompt in
            asked.append(prompt)
            return false
        }
        #expect(!declined)
        #expect(rig.model.draft.comments.count == 2, "nothing is cleared before the answer")
        #expect(rig.model.draft.note == "overall")

        let confirmed = await rig.model.discardReview { prompt in
            asked.append(prompt)
            return true
        }
        #expect(confirmed)
        #expect(asked == ["Discard 2 comments?", "Discard 2 comments?"])
        #expect(rig.model.draft.isEmpty)
    }

    @Test func sendShowsSentNotice() async throws {
        let rig = try await rig()
        #expect(rig.model.reviewBar.isSendEnabled)

        await rig.model.sendReview()

        #expect(rig.sentTexts.count == 1)
        let bar = rig.model.reviewBar
        #expect(bar.statusLine == "Sent to alfred")
        #expect(bar.isVisible, "the notice outlives the cleared comments")
        #expect(!bar.showsCancelQueue)

        rig.model.dismissSendNotice()
        #expect(!rig.model.reviewBar.isVisible)
    }

    @Test func queuedShowsCancel() async throws {
        let rig = try await rig()
        rig.sendResults = [.unreachable(rig.target, text: "t")]

        await rig.model.sendReview()

        let bar = rig.model.reviewBar
        #expect(bar.showsCancelQueue)
        #expect(bar.statusLine?.hasPrefix("Queued") == true)
        #expect(rig.model.draft.comments.count == 2, "a queued review keeps its comments")

        rig.model.cancelQueue()
        #expect(!rig.model.reviewBar.showsCancelQueue)
        #expect(rig.model.reviewBar.statusLine == nil)
    }

    @Test func offlineReadsSendsAfterReconnect() async throws {
        let rig = try await rig()
        rig.source.update { $0.failure = LeoGitError.command(.disconnected) }
        await rig.model.refresh(.manual)
        try #require(rig.model.isStale)

        let bar = rig.model.reviewBar
        let machine = rig.model.git.machineName
        #expect(bar.summary == "2 comments saved as drafts")
        #expect(bar.statusLine == "Sends after \(machine) reconnects")
        #expect(bar.sendTitle == "Send Review to alfred")
        #expect(bar.isSendEnabled, "pressing it queues the review")
    }

    @Test func tooLongDisablesSend() async throws {
        let rig = try await rig(comments: 0)
        let huge = String(repeating: "x", count: 40_000)
        _ = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: huge))

        let bar = rig.model.reviewBar
        #expect(!bar.isSendEnabled)
        #expect(bar.statusLine == "Review too long, send in parts")
        #expect(rig.model.draft.comments.count == 1, "comments are never dropped to make it fit")
    }

    @Test func agentMissingSaysSo() async throws {
        let rig = try await rig()
        rig.sendResults = [.agentMissing(rig.target)]

        await rig.model.sendReview()

        #expect(rig.model.reviewBar.statusLine == "alfred isn't available")
        #expect(rig.model.draft.comments.count == 2)
    }

    // MARK: Discard and the note

    @Test func discardCoversPendingCommentsAndDraftsAndClosesOpenBoxes() async throws {
        let rig = try await rig()
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 1))
        rig.model.setComposerText(box.id, "unfinished")
        let other = rig.makeModel()
        var asked: [String] = []

        _ = await rig.model.discardReview { prompt in
            asked.append(prompt)
            return true
        }

        #expect(asked == ["Discard 2 comments and 1 draft?"])
        #expect(rig.model.draft.comments.isEmpty, "drafts go with the pending comments")
        #expect(rig.model.composers.isEmpty, "the open box closes")
        #expect(other.composers.isEmpty)
        #expect(rig.makeReopenedModel().draft.isEmpty)
    }

    @Test func aDraftAloneCanBeDiscarded() async throws {
        let rig = try await rig(comments: 0)
        let box = try #require(rig.model.openComposer(path: "a.swift", side: .new, line: 1))
        rig.model.setComposerText(box.id, "only a draft")

        #expect(rig.model.reviewBar.canDiscard)
        #expect(rig.model.reviewBar.discardPrompt == "Discard 1 draft?")
    }

    @Test func aNoteAloneAsksAboutTheNote() async throws {
        let rig = try await rig(comments: 0)
        rig.model.setNote("just a note")

        #expect(rig.model.reviewBar.canDiscard)
        #expect(rig.model.reviewBar.discardPrompt == "Discard the note?")
    }

    @Test func aNoteOfOnlyWhitespaceIsNotContent() async throws {
        let rig = try await rig(comments: 0)
        rig.model.setNote("  \n\t ")

        #expect(!rig.model.reviewBar.isVisible)
        #expect(!rig.model.reviewBar.canDiscard)
        #expect(!rig.model.reviewBar.isSendEnabled)
        #expect(rig.model.draft.isEmpty)
        #expect(rig.model.session.reviewPayload() == nil)
    }
}
