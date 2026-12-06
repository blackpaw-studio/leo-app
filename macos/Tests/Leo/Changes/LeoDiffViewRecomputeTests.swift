import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Edits in any view of the file re-diff it 150 ms after the last one, off
/// the main actor, and not at all while the diff isn't on screen.
@MainActor
struct LeoDiffViewRecomputeTests {
    /// Lines typed at the top of the new side, newest first.
    private func type(_ lines: [String], into side: LeoDiffSide) {
        for line in lines { side.buffer.setText(line + "\n" + side.buffer.text) }
    }

    @Test func rapidEditsRecomputeOnce() async throws {
        let sleeper = LeoDebounceSleeper()
        let rig = LeoDiffViewRig { $0.sleep = sleeper.sleep }
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let new = try #require(rig.controller.newSide)

        type((1...5).map { "let typed\($0) = \($0)" }, into: new)
        await leoWaitUntil { sleeper.pending == 1 }
        #expect(sleeper.pending == 1, "one pause, restarted by each edit")
        #expect(rig.controller.recomputeCount == 0, "nothing worked out during the pause")

        sleeper.fire()
        await rig.controller.settle()
        #expect(rig.controller.recomputeCount == 1)
        let styles = try #require(rig.controller.layout?.newStyles)
        #expect((0..<5).allSatisfy { styles.style(ofLine: $0) == .added }, "the typed lines are added")
    }

    @Test func aHiddenDiffRecomputesWhenShown() async throws {
        let sleeper = LeoDebounceSleeper()
        let rig = LeoDiffViewRig { $0.sleep = sleeper.sleep }
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let new = try #require(rig.controller.newSide)

        // Another tab is in front: the diff's view is out of the window.
        rig.window.contentView = nil
        type(["let typed = 1"], into: new)
        for _ in 0..<20 { await Task.yield() }
        #expect(sleeper.pending == 0, "no pause started while hidden")
        #expect(rig.controller.recomputeCount == 0)

        rig.window.contentView = rig.controller.view
        await leoWaitUntil { rig.controller.recomputeCount == 1 }
        await rig.controller.settle()
        #expect(rig.controller.recomputeCount == 1, "shown again: worked out once, at once")
        #expect(rig.controller.layout?.newStyles.style(ofLine: 0) == .added)
    }

    @Test func aResultAnEditOvertookIsDropped() async throws {
        let sleeper = LeoDebounceSleeper()
        let compute = LeoGatedDiffCompute()
        let rig = LeoDiffViewRig {
            $0.sleep = sleeper.sleep
            $0.compute = compute.compute
        }
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let new = try #require(rig.controller.newSide)

        type(["let first = 1"], into: new)
        await leoWaitUntil { sleeper.pending == 1 }
        sleeper.fire()
        await leoWaitUntil { compute.started == 1 }
        try #require(compute.started == 1, "the first diff is being worked out")
        // A second edit lands while the first diff is still being worked out.
        type(["let second = 2"], into: new)
        await leoWaitUntil { sleeper.pending == 1 }
        sleeper.fire()
        await leoWaitUntil { compute.started == 2 }
        try #require(compute.started == 2, "the second diff is being worked out")

        // The newer result lands first; the older one comes back after it.
        await compute.finish(1)
        await leoWaitUntil { rig.controller.layout?.newStyles.style(ofLine: 1) == .added }
        await compute.finish(0)
        for _ in 0..<50 { await Task.yield() }
        let styles = try #require(rig.controller.layout?.newStyles)
        #expect(styles.style(ofLine: 0) == .added && styles.style(ofLine: 1) == .added, "both typed lines stay added")
    }
}

/// A diff computation each call of which waits until the test finishes it.
@MainActor
final class LeoGatedDiffCompute {
    private var gates: [LeoDiffGate] = []
    var started: Int { gates.count }

    func compute(_ input: LeoDiffInput) async -> LeoDiffComputation {
        let gate = LeoDiffGate()
        gates.append(gate)
        await gate.wait()
        return LeoDiffComputation(input)
    }

    func finish(_ call: Int) async {
        await gates[call].open()
    }
}
