import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Closing a Files pane gives the window back (v0.41.0: an empty strip stayed on the right of
/// the content, with the drawer bar stopping short of it): every right-edge item is collapsed or
/// has something to show, and the content reaches the window's right edge.
@MainActor @Suite(.serialized)
struct LeoPaneDockClosedStripTests {
    private static let wideWindow = NSSize(width: 1_724, height: 900)

    /// The window split's right-edge items that are not collapsed: each claims width.
    private func openRightItems(_ harness: LeoPaneDockTestHarness) -> [String] {
        harness.dock.rightSlots.compactMap { slot in
            harness.split.splitViewItem(for: slot).flatMap { $0.isCollapsed ? nil : "\(slot.column)" }
        }
    }

    /// Every slot's state, for a failure message: collapsed, hosted, has something to show, width.
    private func describe(_ harness: LeoPaneDockTestHarness) -> String {
        func slot(_ name: String, _ slot: LeoDockSlotViewController?) -> String {
            guard let slot else { return "\(name)=nil" }
            let width = slot.isViewLoaded ? Int(slot.view.frame.width) : -1
            let collapsed = harness.split.splitViewItem(for: slot)?.isCollapsed.description ?? "-"
            return "\(name)[collapsed=\(collapsed) hosted=\(slot.hosted != nil) open=\(slot.isPaneOpen) w=\(width)]"
        }
        let dock = harness.dock
        return [
            slot("rightOutline", dock.rightOutline), slot("rightStrip", dock.rightStrip),
            slot("ideOutline", dock.ideOutline), slot("ideStrip", dock.ideStrip),
            "placement=\(harness.split.detailColumn.map { "\($0.placement)" } ?? "-") isIDE=\(dock.isIDE)",
            "sidebarCollapsed=\(harness.split.sidebarItem?.isCollapsed.description ?? "-")",
            "window=\(harness.window.contentView?.bounds.width ?? 0)",
        ].joined(separator: " ")
    }

    private func expectContentFillsWindow(_ harness: LeoPaneDockTestHarness, _ step: String) {
        #expect(openRightItems(harness).isEmpty, "\(step): right items still open: \(openRightItems(harness))")
        let windowWidth = harness.window.contentView?.bounds.width ?? 0
        let content = [harness.split.detailItem?.viewController.view, harness.split.detailColumn?.view]
        for view in content.compactMap({ $0 }) {
            #expect(abs(harness.frame(of: view).maxX - windowWidth) <= 1, "\(step): content ends at \(harness.frame(of: view).maxX) of \(windowWidth)")
        }
    }

    private func makeHarness(layout: LeoIDELayout?, sidebarVisible: Bool = true, size: NSSize = wideWindow) -> LeoPaneDockTestHarness {
        let store = layout.map { layout -> LeoIDELayoutStore in
            let store = LeoIDELayoutStore(defaults: nil)
            store.set(layout)
            return store
        }
        return LeoPaneDockTestHarness(
            presence: FakePresence(), store: LeoPaneDockStore(defaults: nil), agentPane: true,
            ideLayout: store, sidebarVisible: sidebarVisible, windowSize: size)
    }

    // MARK: Browse Files

    enum Scenario: CaseIterable { case openThenClose, toggledQuickly, rowsSwitchedWhileOpen, windowResizedWhileOpen }

    /// Classic (no IDE), the dock layout (1a) and the split layout (1b, which also hides the sidebar while open).
    @Test(arguments: [nil, LeoIDELayout.dock, .split], Scenario.allCases)
    func closingBrowseFilesLeavesNoStripOnTheRight(layout: LeoIDELayout?, scenario: Scenario) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = makeHarness(layout: layout)
            defer { harness.close() }
            await harness.settle()
            let sidebarBefore = harness.split.sidebarItem?.isCollapsed
            let agent = LeoEditorAgentContext(host: .local, name: "alpha", workspace: sandbox.root)
            let browser = harness.pane.browser

            switch scenario {
            case .openThenClose:
                await browser.open(agent)
                await harness.settle()
                #expect(harness.split.detailColumn?.placement.isIDE == (layout != nil), "\(String(describing: layout)): Files open: \(describe(harness))")
                await browser.close()
            case .toggledQuickly:
                async let opened: Void = browser.open(agent)
                async let closed: Void = browser.close()
                _ = await (opened, closed)
            case .rowsSwitchedWhileOpen:
                await browser.open(agent)
                await harness.settle()
                harness.panes.activate(.agent(LeoAgentIdentity(host: .local, name: "beta")))
                await harness.settle()
                harness.panes.activate(LeoPaneDockTestHarness.agent)
                await harness.settle()
                await browser.close()
            case .windowResizedWhileOpen:
                await browser.open(agent)
                await harness.settle()
                harness.window.setContentSize(NSSize(width: 1_400, height: 900))
                await harness.settle()
                await browser.close()
                await harness.settle()
                harness.window.setContentSize(Self.wideWindow)
            }
            await harness.settle()

            expectContentFillsWindow(harness, "\(String(describing: layout)) \(scenario) after closing Files: \(describe(harness))")
            #expect(harness.split.sidebarItem?.isCollapsed == sidebarBefore, "\(String(describing: layout)) \(scenario): the sidebar is back as it was: \(describe(harness))")
        }
    }

    @Test func closingTheLastEditorTabLeavesNoStripOnTheRight() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = makeHarness(layout: .dock)
            defer { harness.close() }
            await harness.settle()
            try await harness.openFile(in: sandbox)
            await harness.settle()

            _ = await harness.pane.tabs.closeAll()
            await harness.settle()

            expectContentFillsWindow(harness, "after closing the last tab")
        }
    }

    // MARK: The pinned Changes tab

    /// The Changes toolbar button with Files never opened, then Hide Changes: the strip goes.
    @Test(arguments: [nil, LeoIDELayout.dock, .split])
    func hidingChangesWithFilesNeverOpenedLeavesNoStrip(layout: LeoIDELayout?) async throws {
        let harness = makeHarness(layout: layout)
        defer { harness.close() }
        harness.panes.makeChangesModel = { _, _ in LeoChangesRig(LeoFakeChangesSource()).model }
        await harness.settle()

        harness.pane.showChanges()
        await harness.settle()
        try #require(!openRightItems(harness).isEmpty, "Show Changes opens the strip")
        harness.pane.showEditor()
        await harness.settle()

        expectContentFillsWindow(harness, "after Hide Changes")
    }

    /// Closing Files with Changes in front leaves Changes showing, as the toolbar button left it;
    /// Hide Changes then closes the strip. The tab stays pinned for when Files opens again.
    @Test func theChangesTabHoldsTheStripOnlyWhileItIsInFrontOrFilesIsOpen() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = makeHarness(layout: .dock)
            defer { harness.close() }
            let rig = LeoChangesRig(LeoFakeChangesSource())
            harness.panes.makeChangesModel = { _, _ in rig.model }
            await harness.settle()
            await harness.pane.browser.open(LeoEditorAgentContext(host: .local, name: "alpha", workspace: sandbox.root))
            harness.pane.showChanges()
            await harness.settle()

            await harness.pane.browser.close()
            await harness.settle()
            #expect(!openRightItems(harness).isEmpty, "Changes in front keeps its strip")
            harness.pane.showEditor()
            await harness.settle()
            expectContentFillsWindow(harness, "after Hide Changes")

            #expect(harness.pane.isChangesOpen, "the tab is pinned: it survives")
            await harness.pane.browser.open(LeoEditorAgentContext(host: .local, name: "alpha", workspace: sandbox.root))
            await harness.settle()
            #expect(harness.strip(harness.dock.filesStrip)?.tabBar.items.map(\.title) == ["Changes"], "and is back with Files")
            #expect(!openRightItems(harness).isEmpty || harness.dock.isIDE, "Files open shows the strip")
        }
    }

    // MARK: A file opened from Files

    /// The user opened a file from the Files navigator, then closed Files: the strip stays on the
    /// right and draws the editor (in the window, sized, nothing hidden above it, its text view in
    /// the hierarchy), not an open item with nothing in it.
    @Test(arguments: [nil, LeoIDELayout.dock, .split], Scenario.allCases)
    func aFileOpenedFromFilesStaysDrawnInTheRightStripAfterFilesCloses(layout: LeoIDELayout?, scenario: Scenario) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = makeHarness(layout: layout)
            defer { harness.close() }
            await harness.settle()
            let browser = harness.pane.browser
            await browser.open(LeoEditorAgentContext(host: .local, name: "alpha", workspace: sandbox.root))
            await harness.settle()
            await browser.openFile(try sandbox.file("a.swift", "let a = 1"))
            await harness.settle()

            await browser.close()
            await harness.settle()
            if scenario == .windowResizedWhileOpen {
                harness.window.setContentSize(NSSize(width: 1_400, height: 900))
                await harness.settle()
            }

            let state = "\(String(describing: layout)): \(describe(harness))"
            let slot = try #require(harness.dock.rightStrip)
            let strip = try #require(harness.strip(harness.dock.filesStrip))
            #expect(harness.split.splitViewItem(for: slot)?.isCollapsed == false, "the strip is open: \(state)")
            #expect(slot.hosted === harness.dock.filesStrip, "the right strip hosts Files' strip: \(state)")
            let editor = try #require(strip.shown?.view, "the strip shows the editor: \(state)")
            for (name, view) in [("slot", slot.view), ("strip", strip.view), ("editor", editor), ("text", strip.shown!.textView as NSView)] {
                #expect(view.window === harness.window, "\(name) is in the window: \(state)")
                #expect(!view.isHiddenOrHasHiddenAncestor, "\(name) is hidden: \(state)")
                #expect(harness.frame(of: view).width >= 100 && harness.frame(of: view).height >= 100, "\(name) has no size: \(harness.frame(of: view)) \(state)")
            }
            expectEditorFillsStrip(harness, slot: slot, strip: strip)
        }
    }

    private func expectEditorFillsStrip(_ harness: LeoPaneDockTestHarness, slot: LeoDockSlotViewController, strip: LeoEditorTabsViewController) {
        let slotFrame = harness.frame(of: slot.view)
        let windowWidth = harness.window.contentView?.bounds.width ?? 0
        #expect(abs(slotFrame.maxX - windowWidth) <= 1, "the strip ends at \(slotFrame.maxX) of \(windowWidth)")
        let stripFrame = harness.frame(of: strip.view)
        #expect(abs(stripFrame.minX - slotFrame.minX) <= 1 && abs(stripFrame.maxX - slotFrame.maxX) <= 1, "the strip fills its slot")
    }
}
