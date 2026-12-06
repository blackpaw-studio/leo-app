import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A change-set publish that doesn't change the shown file's diff costs the view nothing, and a
/// view out of its window waits to be shown before working the new diff out.
@MainActor
struct LeoDiffViewPublishTests {
    static let first = "Sources/First.swift"
    static let second = "Sources/Second.swift"

    private func rig() async -> LeoDiffViewRig {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed(Self.first), LeoChangesFixtures.listed(Self.second)])
            state.loaded[Self.first] = LeoDiffFixtures.file(Self.first)
            state.loaded[Self.second] = LeoDiffFixtures.file(Self.second)
        }
        let rig = LeoDiffViewRig(source: source)
        await rig.changes.model.open()
        rig.controller.show(LeoDiffContent(
            file: LeoDiffFixtures.file(Self.first), scope: .allChanges, oldText: LeoDiffFixtures.old, newSide: .text(LeoDiffFixtures.new)))
        rig.layOut()
        return rig
    }

    @Test func aPublishThatTouchesOnlyOtherFilesDoesNotRelayout() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let relayouts = rig.controller.relayoutCount

        rig.changes.source.update {
            $0.loaded[Self.second] = LeoDiffFixtures.file(Self.second, old: LeoDiffFixtures.old, new: LeoDiffFixtures.old + "extra\n")
        }
        await rig.changes.model.refresh(.manual)
        for _ in 0..<50 { await Task.yield() }

        #expect(rig.controller.relayoutCount == relayouts, "the shown file's diff didn't change")
    }

    @Test func aChangeToTheShownFileLaysItOutOnce() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let relayouts = rig.controller.relayoutCount
        let changed = LeoDiffFixtures.file(Self.first, old: LeoDiffFixtures.old, new: LeoDiffFixtures.old + "extra\n")

        rig.changes.source.update { $0.loaded[Self.first] = changed }
        await rig.changes.model.refresh(.manual)
        for _ in 0..<50 { await Task.yield() }

        #expect(rig.controller.relayoutCount == relayouts + 1)
        #expect(rig.controller.content?.file == changed)
    }

    @Test func aViewOutOfItsWindowWaitsToBeShownBeforeWorkingTheNewDiffOut() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let relayouts = rig.controller.relayoutCount
        let changed = LeoDiffFixtures.file(Self.first, old: LeoDiffFixtures.old, new: LeoDiffFixtures.old + "extra\n")

        rig.window.contentView = nil
        rig.changes.source.update { $0.loaded[Self.first] = changed }
        await rig.changes.model.refresh(.manual)
        for _ in 0..<50 { await Task.yield() }
        #expect(rig.controller.relayoutCount == relayouts, "no layout while another tab is in front")
        #expect(rig.controller.recomputeCount == 0)
        #expect(rig.controller.content?.file == changed, "the file is kept for when it is shown")

        rig.window.contentView = rig.controller.view
        await leoWaitUntil { rig.controller.recomputeCount == 1 }
        #expect(rig.controller.recomputeCount == 1, "shown again: worked out once")
        #expect(rig.controller.relayoutCount == relayouts, "caught up by the off-main recompute, not a layout")
    }
}
