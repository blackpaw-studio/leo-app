import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoChangesSendTests {
    private typealias Fx = LeoChangesFixtures

    @Test func aCommentEditedWhileTheSendWasInFlightIsKept() async throws {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        let comment = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "first"))
        let untouched = try #require(rig.model.addComment(path: "a.swift", side: .old, line: 2, body: "second"))
        let gate = LeoDiffGate()
        rig.sendGate = gate

        let sending = Task { await rig.model.sender.sendReview() }
        await leoWaitUntil { rig.sentTexts.count == 1 }
        rig.model.editComment(comment.id, body: "first, reworded")
        await gate.open()
        await sending.value

        // What was delivered is gone; what was edited since was not delivered as it now reads.
        #expect(rig.model.draft.comments.map(\.body) == ["first, reworded"])
        #expect(!rig.model.draft.comments.contains { $0.id == untouched.id })
    }
}
