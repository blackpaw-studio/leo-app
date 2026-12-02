import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A drop edits the layout, and the list reorders under the drag that just
/// ended. The edit runs only once the drag session is over, and a second drag
/// works after a first one.
@MainActor struct LeoSidebarItemDragCommitTests {
    private let agent = LeoSectionDrop.Dragged.agent(LeoAgentRow.ID(host: .local, name: "a"))
    private let other = LeoSectionDrop.Dragged.agent(LeoAgentRow.ID(host: .local, name: "b"))

    @MainActor private final class Deferred {
        var blocks: [@MainActor () -> Void] = []
        func run() { let pending = blocks; blocks = []; pending.forEach { $0() } }
    }

    @Test func theEditWaitsForTheSessionToEndAndTheDragIsOverAtOnce() {
        let deferred = Deferred()
        let drags = LeoSidebarItemDrags(schedule: { deferred.blocks.append($0) })
        var performed: [LeoSectionDrop.Dragged] = []

        drags.commit(payload: drags.begin(agent), perform: { performed.append($0) })

        #expect(performed.isEmpty, "not inside the drag session")
        #expect(drags.currentItem == nil, "the drag itself is over")
        deferred.run()
        #expect(performed == [agent])
    }

    @Test func aPayloadThatIsNotTheCurrentDragsDoesNothing() {
        let deferred = Deferred()
        let drags = LeoSidebarItemDrags(schedule: { deferred.blocks.append($0) })
        _ = drags.begin(agent)

        drags.commit(payload: "someone else's", perform: { _ in Issue.record("must not run") })
        drags.commit(payload: nil, perform: { _ in Issue.record("must not run") })

        #expect(deferred.blocks.isEmpty)
        #expect(drags.currentItem == agent, "the current drag is untouched")
    }

    @Test func aSecondDragWorksAfterTheFirst() {
        let deferred = Deferred()
        let drags = LeoSidebarItemDrags(schedule: { deferred.blocks.append($0) })
        var performed: [LeoSectionDrop.Dragged] = []

        drags.commit(payload: drags.begin(agent), perform: { performed.append($0) })
        deferred.run()
        drags.commit(payload: drags.begin(other), perform: { performed.append($0) })
        deferred.run()

        #expect(performed == [agent, other])
    }

    @Test func theDefaultScheduleWaitsOutTheDragSessionsTrackingLoop() {
        let drags = LeoSidebarItemDrags()
        var performed = false

        drags.commit(payload: drags.begin(agent), perform: { _ in performed = true })

        RunLoop.main.run(mode: .eventTracking, before: Date())
        #expect(!performed, "a drag session runs the loop in its tracking mode")
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 1))
        #expect(performed, "the default mode, once the session is over, runs it")
    }
}
