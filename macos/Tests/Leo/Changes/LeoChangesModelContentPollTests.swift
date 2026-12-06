import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The poll sees a second edit to a file `git status` already lists: its line is the same, only
/// the blob id of what is on disk moves.
@MainActor
struct LeoChangesModelContentPollTests {
    private typealias Fx = LeoChangesFixtures

    private func polling(_ source: LeoFakeChangesSource) async -> LeoChangesRig {
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.setVisible(true)
        rig.working.send(true)
        await leoWaitUntil { rig.sleeper.pending == 1 }
        return rig
    }

    /// Fires one poll and waits for it to finish (the poll parks in the sleeper again).
    private func poll(_ rig: LeoChangesRig, expectingProbes count: Int) async {
        rig.sleeper.fire()
        await leoWaitUntil { rig.sleeper.pending == 1 && rig.source.probeSkips.count == count }
    }

    private func hasLine(_ text: String, in rig: LeoChangesRig, path: String) -> Bool {
        rig.model.files.first { $0.path == path }?.diff.hunks.first?.lines.contains { $0.text == text } == true
    }

    @Test func aSecondEditThatKeepsTheLineCountsIsPickedUpByTheNextPoll() async {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift", new: ["a", "first", "c"])
            state.probe = LeoChangesProbe(head: "h1", entries: ["a modified"], oids: ["a.swift": "oid-1"])
        }
        let rig = await polling(source)
        #expect(hasLine("first", in: rig, path: "a.swift"))

        // Same status line, same +1/−1, different bytes.
        source.update { state in
            state.loaded["a.swift"] = Fx.loaded("a.swift", new: ["a", "second", "c"])
            state.probe.oids = ["a.swift": "oid-2"]
        }
        await poll(rig, expectingProbes: 2)

        #expect(hasLine("second", in: rig, path: "a.swift"))
    }

    @Test func anUntrackedFilesSecondEditIsPickedUpToo() async {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("new.swift", add: 3, del: 0, status: .added)])
            state.loaded["new.swift"] = Fx.loaded("new.swift", old: [], new: ["x", "one", "z"], add: 3, del: 0, status: .added)
            state.probe = LeoChangesProbe(head: "h1", entries: ["new.swift untracked"], oids: ["new.swift": "oid-1"])
        }
        let rig = await polling(source)
        #expect(hasLine("one", in: rig, path: "new.swift"))

        source.update { state in
            state.loaded["new.swift"] = Fx.loaded("new.swift", old: [], new: ["x", "two", "z"], add: 3, del: 0, status: .added)
            state.probe.oids = ["new.swift": "oid-2"]
        }
        await poll(rig, expectingProbes: 2)

        #expect(hasLine("two", in: rig, path: "new.swift"))
    }

    @Test func aPollWhereNothingMovedFetchesNothing() async {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift"), Fx.listed("b.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
            state.loaded["b.swift"] = Fx.loaded("b.swift")
            state.probe = LeoChangesProbe(head: "h1", entries: ["a", "b"], oids: ["a.swift": "oid-a", "b.swift": "oid-b"])
        }
        let rig = await polling(source)
        source.clearCalls()
        await poll(rig, expectingProbes: 1)

        #expect(source.diffCalls.isEmpty)
        #expect(source.listCalls == 0)
    }

    @Test func onlyTheFileWhoseBytesMovedIsFetchedAgain() async {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift"), Fx.listed("b.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
            state.loaded["b.swift"] = Fx.loaded("b.swift")
            state.probe = LeoChangesProbe(head: "h1", entries: ["a", "b"], oids: ["a.swift": "oid-a", "b.swift": "oid-b"])
        }
        let rig = await polling(source)
        source.update { $0.probe.oids["b.swift"] = "oid-b2" }
        source.clearCalls()
        await poll(rig, expectingProbes: 1)

        #expect(source.diffCalls == [["b.swift"]])
    }

    /// A file already known to be large is not read again every three seconds.
    @Test func theProbeSkipsFilesAlreadyKnownToBeLarge() async {
        let big = LeoChangedFile(diff: Fx.diff("big.log").withoutHunks, state: .large, additions: 90_000, deletions: 0)
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift"), big])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
            state.probe = LeoChangesProbe(head: "h1", entries: ["a", "big"], oids: ["a.swift": "oid-a"])
        }
        let rig = await polling(source)
        await poll(rig, expectingProbes: 2)

        #expect(source.probeSkips.first == [], "nothing is known before the first list")
        #expect(source.probeSkips.last == ["big.log"])
    }
}
