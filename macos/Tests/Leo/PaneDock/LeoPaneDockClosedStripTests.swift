import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Closing a Files pane gives the window back (v0.41.0: an empty strip stayed
/// on the right of the content, with the drawer bar stopping short of it).
@MainActor
struct LeoPaneDockClosedStripTests {
    /// The window split's items to the right of the content: any that is not
    /// collapsed claims width.
    private func openRightItems(_ harness: LeoPaneDockTestHarness) -> [String] {
        harness.dock.rightSlots.compactMap { slot in
            harness.split.splitViewItem(for: slot).flatMap { $0.isCollapsed ? nil : "\(slot.column)" }
        }
    }

    private func expectContentFillsWindow(_ harness: LeoPaneDockTestHarness, _ step: String) {
        #expect(openRightItems(harness).isEmpty, "\(step): right items still open: \(openRightItems(harness))")
        let content = harness.frame(of: harness.split.detailItem!.viewController.view)
        let windowWidth = harness.window.contentView?.bounds.width ?? 0
        #expect(abs(content.maxX - windowWidth) <= 1, "\(step): the content ends at \(content.maxX) of \(windowWidth)")
    }

    /// Classic (no IDE), the dock layout (1a) and the split layout (1b, which also hides the sidebar while open).
    @Test(arguments: [nil, LeoIDELayout.dock, .split], [false, true])
    func closingBrowseFilesLeavesNoStripOnTheRight(layout: LeoIDELayout?, sidebarVisible: Bool) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = layout.map { layout -> LeoIDELayoutStore in
                let store = LeoIDELayoutStore(defaults: nil)
                store.set(layout)
                return store
            }
            let harness = LeoPaneDockTestHarness(
                presence: FakePresence(), store: LeoPaneDockStore(defaults: nil), agentPane: true,
                ideLayout: store, sidebarVisible: sidebarVisible)
            defer { harness.close() }
            await harness.settle()
            let sidebarBefore = harness.split.sidebarItem?.isCollapsed
            await harness.pane.browser.open(LeoEditorAgentContext(host: .local, name: "alpha", workspace: sandbox.root))
            await harness.settle()
            try #require(harness.split.detailColumn?.placement.isIDE == (layout != nil), "Files open: wrong placement")

            await harness.pane.browser.close()
            await harness.settle()

            expectContentFillsWindow(harness, "after closing Files")
            #expect(harness.split.sidebarItem?.isCollapsed == sidebarBefore, "the sidebar is back as it was")
        }
    }

    @Test func closingTheLastEditorTabLeavesNoStripOnTheRight() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = LeoPaneDockTestHarness(
                presence: FakePresence(), store: LeoPaneDockStore(defaults: nil), agentPane: true,
                ideLayout: LeoIDELayoutStore(defaults: nil))
            defer { harness.close() }
            await harness.settle()
            try await harness.openFile(in: sandbox)
            await harness.settle()

            _ = await harness.pane.tabs.closeAll()
            await harness.settle()

            expectContentFillsWindow(harness, "after closing the last tab")
        }
    }

    /// Looking at a changed file puts the Changes tab in the Files strip; closing Files afterwards
    /// closes that strip too (the tab is Files' own, there is nothing to look at without it).
    @Test(arguments: [nil, LeoIDELayout.dock, .split])
    func closingBrowseFilesAfterLookingAtChangesLeavesNoStripOnTheRight(layout: LeoIDELayout?) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = layout.map { layout -> LeoIDELayoutStore in
                let store = LeoIDELayoutStore(defaults: nil)
                store.set(layout)
                return store
            }
            let harness = LeoPaneDockTestHarness(
                presence: FakePresence(), store: LeoPaneDockStore(defaults: nil), agentPane: true,
                ideLayout: store, sidebarVisible: true)
            defer { harness.close() }
            let rig = LeoChangesRig(LeoFakeChangesSource())
            harness.panes.makeChangesModel = { _, _ in rig.model }
            await harness.settle()
            await harness.pane.browser.open(LeoEditorAgentContext(host: .local, name: "alpha", workspace: sandbox.root))
            harness.pane.showChanges()
            await harness.settle()

            await harness.pane.browser.close()
            await harness.settle()

            expectContentFillsWindow(harness, "after closing Files with Changes shown")
        }
    }
}
