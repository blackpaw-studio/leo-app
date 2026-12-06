import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Changes tab stays first (spec: it can't be dragged after other tabs). A strip drag carries the
/// whole Files pane to another dock edge, so no tab is ever dragged in front of or behind another.
@MainActor
struct LeoPaneDockChangesTabTests {
    @Test func noTabCanBeDraggedAcrossTheChangesTab() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = LeoPaneDockTestHarness(presence: FakePresence(), store: LeoPaneDockStore(defaults: nil))
            defer { harness.close() }
            let rig = LeoChangesRig(LeoFakeChangesSource())
            harness.panes.makeChangesModel = { _, _ in rig.model }
            try await harness.openFile(in: sandbox)
            harness.pane.showChanges()
            await harness.settle()
            let bar = try #require(harness.strip(harness.dock.filesStrip)?.tabBar)
            try #require(bar.items.map(\.title) == ["Changes", "a.swift"])

            // Both tabs carry the Files pane as a whole; there is no per-tab drag to reorder with.
            #expect(bar.dragPane(forItemAt: 0) == .files)
            #expect(bar.dragPane(forItemAt: 1) == .files)

            // Dropping that pane on another edge moves the strip; the tabs keep their order.
            bar.onDock(.files, .below)
            await harness.settle()
            let moved = try #require(harness.strip(harness.dock.filesStrip)?.tabBar)
            #expect(moved.items.map(\.title) == ["Changes", "a.swift"])
            #expect(moved.items.first?.isChanges == true)
        }
    }
}
