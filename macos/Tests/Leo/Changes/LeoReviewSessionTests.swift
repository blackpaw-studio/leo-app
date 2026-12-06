import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Two windows on one agent are one review: its comments, Viewed marks and queued send are shared,
/// and what is written to disk is never one window's stale copy.
@MainActor
struct LeoReviewSessionTests {
    private typealias Fx = LeoChangesFixtures

    private func source(_ fallback: LeoChangeFallback? = nil) -> LeoFakeChangesSource {
        LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift")], fallback: fallback)
            state.loaded["a.swift"] = Fx.loaded("a.swift")
        }
    }

    private func comment(_ body: String) -> LeoReviewComment {
        LeoReviewComment(path: "a.swift", side: .new, line: 2, lineText: "B", contextBefore: ["a"], contextAfter: ["c"], body: body)
    }

    @Test func aCommentInOneWindowIsInTheOtherAtOnceAndNeitherWindowsWriteIsLost() async {
        let rig = LeoChangesRig(source())
        let a = rig.model!
        let b = rig.makeModel()
        await a.open()
        await b.open()

        a.addComment(path: "a.swift", side: .new, line: 2, body: "from a")
        b.addComment(path: "a.swift", side: .new, line: 2, body: "from b")

        #expect(Set(a.draft.comments.map(\.body)) == ["from a", "from b"])
        #expect(Set(b.draft.comments.map(\.body)) == ["from a", "from b"])
        #expect(Set(rig.makeReopenedModel().draft.comments.map(\.body)) == ["from a", "from b"], "the file holds both")
    }

    @Test func aViewedMarkInOneWindowShowsInTheOther() async {
        let rig = LeoChangesRig(source())
        let a = rig.model!
        let b = rig.makeModel()
        await a.open()
        await b.open()

        a.toggleViewed("a.swift")

        #expect(b.isViewed("a.swift"))
    }

    /// A window on another scope reads the file differently; that must not erase what this one marked.
    @Test func aViewedMarkSurvivesAnotherWindowRefreshingOnAnotherScope() async {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift")])
            state.lists[.commit("abc")] = Fx.set([Fx.listed("a.swift")], scope: .commit("abc"))
            state.loaded["a.swift"] = Fx.loaded("a.swift")
        }
        let rig = LeoChangesRig(source)
        let a = rig.model!
        await a.open()
        a.toggleViewed("a.swift")
        #expect(a.isViewed("a.swift"))

        // Window B shows one commit, where the same file reads differently.
        source.update { $0.loaded["a.swift"] = Fx.loaded("a.swift", new: ["a", "other", "c"]) }
        let b = rig.makeModel()
        await b.setScope(.commit("abc"))
        await b.open()

        #expect(!b.isViewed("a.swift"), "B shows other content")
        #expect(a.isViewed("a.swift"))
    }

    @Test func sendingFromOneWindowClearsTheOthersDraft() async {
        let rig = LeoChangesRig(source())
        let a = rig.model!
        let b = rig.makeModel()
        await a.open()
        await b.open()
        b.addComment(path: "a.swift", side: .new, line: 2, body: "why?")

        await a.sendReview()

        #expect(rig.sentTexts.count == 1)
        #expect(b.draft.isEmpty)
        #expect(b.sendStatus == .sent(agent: "alfred"))
    }

    /// Both windows come up on a queued review the machine is already connected for: one message.
    @Test func aRestoredQueuedReviewIsSentOnceHoweverManyWindowsAreOpen() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-review-\(UUID().uuidString)", isDirectory: true)
        let queued = LeoReviewDraft(comments: [comment("why?")], note: "", queued: true)
        try? LeoReviewDraftStore(directory: directory).save(queued, host: "local", agent: "alfred")
        let rig = LeoChangesRig(source(), directory: directory)
        let gate = LeoDiffGate()
        rig.sendGate = gate
        let a = rig.model!
        let b = rig.makeModel()

        // Every window's sender has either started its send or has nothing to send; none still waits.
        await leoWaitUntil { a.sendStatus != .queued && b.sendStatus != .queued }
        await gate.open()
        await leoWaitUntil { a.sendStatus == .sent(agent: "alfred") && b.sendStatus == .sent(agent: "alfred") }

        #expect(rig.sentTexts.count == 1)
        #expect(a.draft.isEmpty && b.draft.isEmpty)
    }

    // MARK: A restored queue knows its scope

    @Test func aRestoredQueuedReviewNamesTheScopeAndBaseItWasWrittenIn() async {
        let rig = LeoChangesRig(source())
        rig.connection.send(false)
        rig.sendResults = [.unreachable(rig.target, text: "t")]
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        await rig.model.sendReview()
        #expect(rig.model.sendStatus == .queued)
        rig.model.stop()  // the app quits

        // Started again, the model has not loaded a diff: it must not guess the scope.
        let restarted = rig.makeReopenedModel()
        rig.connection.send(true)
        await leoWaitUntil { restarted.sendStatus == .sent(agent: "alfred") }

        #expect(rig.sentTexts.last?.contains("All changes vs main") == true)
    }

    @Test func aRestoredQueuedReviewWrittenInAFallbackSaysUncommitted() async {
        let rig = LeoChangesRig(source(.noCommonAncestor(base: "main")))
        rig.connection.send(false)
        rig.sendResults = [.unreachable(rig.target, text: "t")]
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        await rig.model.sendReview()
        rig.model.stop()

        let restarted = rig.makeReopenedModel()
        rig.connection.send(true)
        await leoWaitUntil { restarted.sendStatus == .sent(agent: "alfred") }

        #expect(rig.sentTexts.last?.contains("Uncommitted changes") == true)
    }

    /// A window that has not loaded a diff knows nothing about scope, so it must not overwrite the one saved.
    @Test func sendingFromAWindowWithNoDiffLoadedKeepsTheSavedScope() async {
        let rig = LeoChangesRig(source())
        rig.connection.send(false)
        rig.sendResults = [.unreachable(rig.target, text: "t"), .unreachable(rig.target, text: "t")]
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        await rig.model.sendReview()
        rig.model.stop()

        let restarted = rig.makeReopenedModel()  // never opened: no diff
        await restarted.sendReview()
        #expect(restarted.draft.context == LeoReviewContext(scope: .allChanges, base: "main"))

        rig.connection.send(true)
        await leoWaitUntil { restarted.sendStatus == .sent(agent: "alfred") }
        #expect(rig.sentTexts.last?.contains("All changes vs main") == true)
    }

    @Test func aNoteTypedBeforeAnyDiffLoadedDoesNotInventAScope() {
        let rig = LeoChangesRig(source())

        rig.model.setNote("overall")

        #expect(rig.model.draft.context == nil)
    }
}
