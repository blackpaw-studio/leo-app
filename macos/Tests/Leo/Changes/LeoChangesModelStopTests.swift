import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoChangesModelStopTests {
    private typealias Fx = LeoChangesFixtures

    @MainActor private final class Builds {
        var count = 0
    }

    @Test func nothingIsBuiltOrFetchedAfterStop() async {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift")])
            state.loaded["a.swift"] = Fx.loaded("a.swift")
        }
        let builds = Builds()
        let rig = LeoChangesRig(source) { dependencies in
            dependencies.source = {
                builds.count += 1
                return source
            }
        }
        await rig.model.open()
        rig.model.stop()
        builds.count = 0
        source.clearCalls()

        // The refreshes a trigger had already queued when the row went away.
        await rig.model.refresh(.save(path: "a.swift"))
        await rig.model.refresh(.agentIdle)
        await rig.model.refresh(.manual)
        await rig.model.open()
        await rig.model.loadAnyway("a.swift")

        #expect(builds.count == 0)
        #expect(source.calls.isEmpty)
    }

    @Test func aStoppedModelDoesNotStartPolling() async {
        let rig = LeoChangesRig(LeoFakeChangesSource())
        await rig.model.open()
        rig.model.stop()

        rig.model.setVisible(true)
        rig.working.send(true)
        await rig.model.refresh(.manual)

        #expect(rig.sleeper.pending == 0)
        #expect(rig.sleepDurations.isEmpty)
    }
}
