import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoChangesModelRetryTests {
    private typealias Fx = LeoChangesFixtures

    /// A model that is open, visible and polling, parked in its first sleep.
    private func polling(_ source: LeoFakeChangesSource) async -> LeoChangesRig {
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.setVisible(true)
        rig.working.send(true)
        await leoWaitUntil { rig.sleeper.pending == 1 }
        return rig
    }

    @Test func aPollWhoseDiffsFailedIsRetriedByTheNextPollEvenWhenStatusStayedPut() async throws {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift"), Fx.listed("b.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
            state.loaded["b.swift"] = Fx.loaded("b.swift")
        }
        let rig = await polling(source)
        // b changes, but its diff can't be fetched this time.
        source.update { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift"), Fx.listed("b.swift", add: 3, del: 1)])
            state.probe = LeoChangesProbe(head: "h1", entries: ["b changed"])
            state.loaded["b.swift"] = Fx.loaded("b.swift", new: ["a", "edited", "c"], add: 3, del: 1)
            state.diffFailures[["b.swift"]] = LeoGitError.command(.disconnected)
        }
        rig.sleeper.fire()
        await leoWaitUntil { rig.model.isStale }
        await rig.model.settle()
        #expect(rig.model.isStale)
        // A stale model parks two sleeps on the sleeper: its age ticker's, and the poll's once the
        // poll has finished. Firing before the second is parked would wake the ticker only, and the
        // poll would never run again.
        await leoWaitUntil { rig.sleeper.pending == 2 }
        try #require(rig.sleeper.pending == 2, "the poll is parked again")

        // The machine is back and status is exactly what it was: the failed file is still owed.
        source.update { $0.diffFailures = [:] }
        source.clearCalls()
        rig.sleeper.fire()
        // Wait on the outcome: the poll needs several main-actor hops before it has a load for
        // `settle()` to see.
        await leoWaitUntil { !rig.model.isStale && !source.diffCalls.isEmpty }
        await rig.model.settle()
        #expect(!rig.model.isStale)

        #expect(source.diffCalls == [["b.swift"]])
        #expect(rig.model.files.first { $0.path == "b.swift" }?.diff.hunks.first?.lines.contains { $0.text == "edited" } == true)
    }

    /// A poll that was just fired has not started yet (its task resumes on the main actor's next
    /// turn): `settle()` still waits for it, so a test never reads the model before the poll ran.
    @Test func settleWaitsForAPollThatWasJustFired() async {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
        }
        let rig = await polling(source)
        let probes = source.calls.filter { if case .probe = $0 { true } else { false } }.count

        source.update { $0.probe = LeoChangesProbe(head: "h1", entries: ["a changed"]) }
        rig.sleeper.fire()
        await rig.model.settle()

        #expect(source.calls.filter { if case .probe = $0 { true } else { false } }.count == probes + 1, "the poll ran before settle returned")
    }
}
