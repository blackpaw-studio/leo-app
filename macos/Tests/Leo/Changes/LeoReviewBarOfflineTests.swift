import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The review bar while the machine is away: one phrase for what is kept (08b), not a count and a second count.
struct LeoReviewBarOfflineTests {
    private func bar(comments: Int, drafts: Int, hasNote: Bool = false) -> LeoReviewBarModel {
        LeoReviewBarModel(
            commentCount: comments, draftCount: drafts, hasNote: hasNote, agent: "alfred", offlineMachine: "Dionysus", status: .idle,
            isSendEnabled: true)
    }

    @Test func oneCommentSaysItIsSavedAsADraftInTheSingular() {
        #expect(bar(comments: 1, drafts: 0).summary == "1 comment saved as a draft")
    }

    @Test func manyCommentsAreSavedAsDrafts() {
        #expect(bar(comments: 2, drafts: 0).summary == "2 comments saved as drafts")
    }

    @Test func aBoxWithWordsJoinsTheCountInsteadOfAddingASecondOne() {
        let model = bar(comments: 1, drafts: 1)
        #expect(model.summary == "2 comments saved as drafts")
        #expect(model.draftSuffix == nil, "no '+ 1 draft' beside it")
    }

    @Test func onlineStillShowsTheDraftSuffix() {
        let model = LeoReviewBarModel(
            commentCount: 1, draftCount: 1, hasNote: false, agent: "alfred", offlineMachine: nil, status: .idle, isSendEnabled: true)
        #expect(model.summary == "1 comment")
        #expect(model.draftSuffix == "+ 1 draft")
    }
}
