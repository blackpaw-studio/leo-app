import AppKit
import GhosttyKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// Step 13b in a real window around a real Ghostty surface: the IDE layouts
/// (engine spec 1a/1b) move the agent's own terminal column into the drawer
/// as its Agent tab, and back, without ever recreating it.
///
/// Files opens on an agent row and the layout store flips, as the toolbar
/// does; the surface runs `/bin/cat` (never an agent). The window is never
/// made key (suites share one app): first responder works without it.
@MainActor @Suite(.serialized, .hostOnly)
struct LeoIDEReparentTests {
    private static var ghostty: Ghostty.App? { (NSApp.delegate as? AppDelegate)?.ghostty }

    @Test(.enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } })
    func agentHostIsTheSameInstanceAcrossClassicDockSplitClassic() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make()
            defer { harness.close() }
            let host = harness.terminalDock.dropHost
            let classicTree = harness.controllerTree()
            #expect(harness.column.placement == .classic)
            #expect(host.parent === harness.terminalDock)

            await harness.openFiles(in: sandbox)
            #expect(harness.column.placement == .dock)
            #expect(harness.terminalDock.dropHost === host)
            #expect(host.parent === harness.column.paneViewController, "the Agent tab hosts the terminal column")
            #expect(host.view.isDescendant(of: harness.column.paneViewController.view))
            #expect(harness.dock.outline?.parent === harness.dock.ideOutline, "Files' outline is in the main area")
            #expect(harness.dock.filesStrip?.parent === harness.dock.ideStrip, "Files' tabs are in the main area")
            #expect(harness.column.paneViewController.shownTabs.first?.id == LeoAgentPaneTab.agentID)

            harness.ideLayout.set(.split)
            await harness.settle()
            #expect(harness.column.placement == .split)
            #expect(host.parent === harness.column.paneViewController)
            #expect(harness.column.splitView.isVertical, "1b: the drawer sits on the right")

            await harness.closeFiles()
            #expect(harness.column.placement == .classic)
            #expect(host.parent === harness.terminalDock)
            #expect(harness.terminalDock.splitViewItems.first === harness.terminalDock.terminalItem)
            #expect(!harness.column.splitView.isVertical)
            #expect(harness.controllerTree() == classicTree, "back to today's tree")
        }
    }

    /// Mockups 01a and 01b: Files' outline runs the column's full height
    /// beside the editor, and the drawer never reaches under it (1a: below
    /// the editor only; 1b: on the right).
    @Test(.enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } })
    func theOutlineRunsFullHeightAndTheDrawerNeverSitsUnderIt() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make()
            defer { harness.close() }
            await harness.openFiles(in: sandbox)
            for layout in [LeoIDELayout.dock, .split] {
                harness.ideLayout.set(layout)
                await harness.settle()
                let outline = try #require(harness.dock.outline).view
                let drawer = harness.column.paneViewController.view
                let outlineFrame = outline.convert(outline.bounds, to: nil)
                let drawerFrame = drawer.convert(drawer.bounds, to: nil)
                try #require(!outlineFrame.isEmpty && outline.window === harness.window, "\(layout): the outline isn't showing")
                try #require(!drawerFrame.isEmpty && drawer.window === harness.window, "\(layout): the drawer isn't showing")
                #expect(drawerFrame.minX >= outlineFrame.maxX, "\(layout): the drawer reaches under the outline")
                #expect(outlineFrame.minY <= drawerFrame.minY, "\(layout): the outline stops above the drawer")
                // Our own constant, not a platform value: the navigator opens at it and the editor gets the rest.
                #expect(
                    abs(outlineFrame.width - LeoDetailFrameController.openingOutlineWidth) <= 0.5,
                    "\(layout): the outline opened \(outlineFrame.width) wide")
            }
        }
    }

    /// With a file open in the editor, the IDE layouts still open the navigator
    /// at its own width: the editor's group split sits inside the frame's column
    /// there, and its width pin once outvoted the outline's hold (the outline
    /// opened ~880 pt wide, in the dock layout and before any toggle).
    @Test(.enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } })
    func theOutlineOpensAtItsWidthWithAFileOpenInTheEditor() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make()
            defer { harness.close() }
            await harness.openFiles(in: sandbox)
            try await harness.openFile(sandbox.file("a.swift", "let a = 1"))
            for layout in [LeoIDELayout.dock, .split] {
                harness.ideLayout.set(layout)
                await harness.settle()
                let outline = try #require(harness.dock.outline).view
                let outlineFrame = outline.convert(outline.bounds, to: nil)
                try #require(!outlineFrame.isEmpty && outline.window === harness.window, "\(layout): the outline isn't showing")
                #expect(
                    abs(outlineFrame.width - LeoDetailFrameController.openingOutlineWidth) <= 0.5,
                    "\(layout): the outline opened \(outlineFrame.width) wide")
            }
        }
    }

    /// Closing Files hands the window back: no right-edge item stays open, and the content (the
    /// detail, the column in it, the drawer under the terminal) reaches the window's right edge.
    @Test(
        .enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } },
        arguments: [LeoIDELayout.dock, .split], [true, false])
    func closingFilesGivesTheWindowBack(layout: LeoIDELayout, sidebarVisible: Bool) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make(sidebarVisible: sidebarVisible)
            defer { harness.close() }
            harness.ideLayout.set(layout)
            await harness.openFiles(in: sandbox)
            try #require(harness.column.placement.isIDE)

            await harness.closeFiles()

            let width = harness.window.contentView?.bounds.width ?? 0
            let rightOpen = harness.dock.rightSlots.filter { harness.split.splitViewItem(for: $0)?.isCollapsed == false }
            #expect(rightOpen.isEmpty, "right slots open: \(rightOpen.map(\.column))")
            let detail = harness.split.detailItem!.viewController.view
            let column = harness.column.view
            let drawer = harness.column.paneViewController.view
            for (name, view) in [("detail", detail), ("column", column), ("drawer", drawer)] {
                let frame = view.convert(view.bounds, to: nil)
                #expect(abs(frame.maxX - width) <= 1, "\(layout): \(name) ends at \(frame.maxX) of \(width): \(frame)")
            }
        }
    }

    /// A file opened from Files, then Files closed (the real surface in the terminal column): the
    /// editor strip is back on the right edge and draws the editor, not an open item with nothing in it.
    @Test(
        .enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } },
        arguments: [LeoIDELayout.dock, .split], [true, false])
    func aFileOpenedFromFilesIsDrawnInTheRightStripAfterFilesCloses(layout: LeoIDELayout, sidebarVisible: Bool) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make(sidebarVisible: sidebarVisible)
            defer { harness.close() }
            harness.ideLayout.set(layout)
            await harness.openFiles(in: sandbox)
            await harness.openFileFromNavigator(try sandbox.file("a.swift", "let a = 1"))

            await harness.closeFiles()

            let slot = try #require(harness.dock.rightStrip)
            let strip = try #require(harness.dock.filesStrip?.activeChild as? LeoEditorTabsViewController)
            let item = try #require(harness.split.splitViewItem(for: slot))
            #expect(!item.isCollapsed, "\(layout): the strip is open")
            #expect(slot.hosted === harness.dock.filesStrip, "\(layout): the right strip hosts Files' strip")
            let text = try #require(strip.shown?.textView, "\(layout): the strip shows the editor")
            for (name, view) in [("slot", slot.view), ("strip", strip.view), ("text", text as NSView)] {
                let frame = view.convert(view.bounds, to: nil)
                #expect(view.window === harness.window && !view.isHiddenOrHasHiddenAncestor, "\(layout): \(name) isn't showing")
                #expect(frame.width >= 100 && frame.height >= 100, "\(layout): \(name) has no size: \(frame)")
            }
            let width = harness.window.contentView?.bounds.width ?? 0
            let slotFrame = slot.view.convert(slot.view.bounds, to: nil)
            #expect(abs(slotFrame.maxX - width) <= 1, "\(layout): the strip ends at \(slotFrame.maxX) of \(width)")
        }
    }

    @Test(.enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } })
    func surfaceIsNeverDeallocatedOrRecreated() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make()
            defer { harness.close() }
            weak var surface = harness.surface
            let surfaceID = try #require(surface.map(ObjectIdentifier.init))
            // The representable's own view: SwiftUI rebuilding it makes a new one.
            let representableID = try #require(surface?.enclosingScrollView.map(ObjectIdentifier.init))

            @MainActor func expectTheSameSurface(_ step: String, inDrawer: Bool) {
                let found = harness.window.contentView.flatMap(LeoIDEReparentHarness.findSurface)
                let drawer = harness.column.paneViewController.view
                #expect(found?.isDescendant(of: drawer) == inDrawer, "\(step): the surface isn't where the layout puts it")
                #expect(surface != nil, "\(step): the surface was freed")
                #expect(found.map(ObjectIdentifier.init) == surfaceID, "\(step): another surface is on screen")
                #expect(found?.enclosingScrollView.map(ObjectIdentifier.init) == representableID, "\(step): SwiftUI rebuilt the representable")
                #expect(found?.window === harness.window, "\(step): the surface left the window")
            }

            await harness.openFiles(in: sandbox)
            expectTheSameSurface("dock", inDrawer: true)
            harness.ideLayout.set(.split)
            await harness.settle()
            expectTheSameSurface("split", inDrawer: true)
            harness.ideLayout.set(.dock)
            await harness.settle()
            expectTheSameSurface("dock again", inDrawer: true)
            await harness.closeFiles()
            expectTheSameSurface("classic", inDrawer: false)
        }
    }

    @Test(.enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } })
    func focusedSurfaceStaysFirstResponder() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make()
            defer { harness.close() }
            let surface = try #require(harness.surface)
            try #require(harness.window.makeFirstResponder(surface))

            await harness.openFiles(in: sandbox)
            #expect(surface.isDescendant(of: harness.column.paneViewController.view), "dock: the surface moved to the drawer")
            #expect(harness.window.firstResponder === surface, "dock: \(String(describing: harness.window.firstResponder))")
            harness.ideLayout.set(.split)
            await harness.settle()
            #expect(harness.window.firstResponder === surface, "split: \(String(describing: harness.window.firstResponder))")
            await harness.closeFiles()
            #expect(harness.window.firstResponder === surface, "classic: \(String(describing: harness.window.firstResponder))")
        }
    }

    /// Collapsing 1a's drawer takes the agent's column off screen with the keyboard in it:
    /// the keyboard goes to the editor strip, not to the departed surface.
    @Test(.enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } })
    func collapsingTheDockDrawerMovesTheKeyboardToTheEditor() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make()
            defer { harness.close() }
            let surface = try #require(harness.surface)
            await harness.openFiles(in: sandbox)
            try #require(harness.window.makeFirstResponder(surface))
            try #require(harness.agentPane.isExpanded)

            harness.agentPane.toggle()
            await harness.settle()

            let responder = harness.window.firstResponder as? NSView
            let main = [harness.dock.ideOutline, harness.dock.ideStrip].compactMap { $0?.view }
            #expect(responder !== surface && !(responder?.isDescendant(of: surface) ?? false), "the keyboard is still in the departed surface")
            #expect(main.contains { responder?.isDescendant(of: $0) == true }, "first responder: \(String(describing: responder))")
        }
    }

    /// 1b's drawer never collapses, so it has no chevron to collapse it with.
    @Test(.enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } })
    func theSplitDrawerHasNoChevron() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make()
            defer { harness.close() }
            let pane = harness.column.paneViewController
            #expect(pane.isChevronShown, "classic")
            await harness.openFiles(in: sandbox)
            #expect(pane.isChevronShown, "dock")
            harness.ideLayout.set(.split)
            await harness.settle()
            #expect(!pane.isChevronShown, "split")
            harness.ideLayout.set(.dock)
            await harness.settle()
            #expect(pane.isChevronShown, "dock again")
        }
    }

    @Test(
        .enabled("needs the test host app's Ghostty.App") { await MainActor.run { Self.ghostty?.app != nil } },
        arguments: [true, false])
    func sidebarRestoredOnlyIfIDECollapsedIt(_ sidebarVisible: Bool) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = try await LeoIDEReparentHarness.make(sidebarVisible: sidebarVisible)
            defer { harness.close() }
            let sidebar = try #require(harness.split.sidebarItem)
            try #require(sidebar.isCollapsed == !sidebarVisible)
            harness.ideLayout.set(.split)

            await harness.openFiles(in: sandbox)
            #expect(sidebar.isCollapsed, "1b collapses the agents sidebar")

            harness.ideLayout.set(.dock)
            await harness.settle()
            #expect(sidebar.isCollapsed == !sidebarVisible, "leaving 1b gives back only what it took")
            #expect(harness.autoCollapses == (sidebarVisible ? 1 : 0))
            #expect(harness.autoRestores == (sidebarVisible ? 1 : 0))
        }
    }
}

/// A real window around the window split (sidebar, terminal column over the
/// agent drawer, Files docked right) whose terminal is a real surface.
@MainActor private final class LeoIDEReparentHarness {
    static let row = LeoRowKey.agent(LeoAgentIdentity(host: .local, name: "alpha"))
    static let windowSize = NSSize(width: 1_400, height: 800)

    let panes: LeoRowPanes
    let ideLayout = LeoIDELayoutStore(defaults: nil)
    let agentPane: LeoAgentPaneModel
    let split: LeoSplitViewController
    let window: NSWindow
    /// Held by the detail's SwiftUI view only.
    private(set) weak var surface: Ghostty.SurfaceView?
    private(set) var autoCollapses = 0
    private(set) var autoRestores = 0

    private init(app: ghostty_app_t, sidebarVisible: Bool) {
        let defaults = LeoInMemoryDefaults()
        panes = LeoRowPanes(makeAccess: { _ in LeoFileAccessor.local() }, confirm: { _, _ in .cancel }, presence: FakePresence())
        panes.activate(Self.row)
        agentPane = LeoAgentPaneModel(
            surfaces: nil, settings: LeoBuiltInPaneSettings(defaults: defaults), store: LeoAgentPaneStateStore(defaults: defaults))
        let surface = Ghostty.SurfaceView(app, baseConfig: .leoStandIn())
        self.surface = surface
        var collapse: () -> Void = {}
        var restore: () -> Void = {}
        let components = LeoSplitViewControllerFactory.make(
            isSidebarVisible: sidebarVisible, preferredWidth: 240, onDividerWidthChange: { _ in },
            sidebar: AnyView(Color.clear), detail: AnyView(SurfaceHost(surface: surface)),
            panes: panes, paneDock: LeoPaneDockStore(defaults: defaults), agentPane: agentPane, ideLayout: ideLayout,
            onSidebarAutoCollapse: { collapse() }, onSidebarAutoRestore: { restore() })
        split = components.controller
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.windowSize), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = split
        window.setContentSize(Self.windowSize)
        collapse = { [weak self] in self?.autoCollapses += 1 }
        restore = { [weak self] in self?.autoRestores += 1 }
        agentPane.setAgent(LeoAgentPaneAgent(
            ref: LeoPluginAgentRef(machine: "localhost", name: "alpha"),
            identity: LeoAgentIdentity(host: .local, name: "alpha", workspace: "/w/alpha")))
    }

    static func make(sidebarVisible: Bool = false) async throws -> LeoIDEReparentHarness {
        let app = try #require((NSApp.delegate as? AppDelegate)?.ghostty.app, "the test host has no Ghostty.App")
        let harness = LeoIDEReparentHarness(app: app, sidebarVisible: sidebarVisible)
        await harness.settle()
        try #require(harness.surface?.window === harness.window, "the surface never joined its window")
        return harness
    }

    var dock: LeoPaneDockController { split.paneDock! }
    var terminalDock: LeoTerminalDockController { dock.terminalDock }
    var column: LeoDetailColumnController { split.detailColumn! }
    private var pane: LeoRowPane { panes.active }

    func openFiles(in sandbox: LeoFileSandbox) async {
        await pane.browser.open(LeoEditorAgentContext(host: .local, name: "alpha", workspace: sandbox.root))
        await settle()
    }

    func openFile(_ path: String) async throws {
        try await pane.tabs.open(LeoEditorFileID(host: .local, path: path))
        await settle()
    }

    /// A click on a row in Files: the navigator's own open path.
    func openFileFromNavigator(_ path: String) async {
        await pane.browser.openFile(path)
        await settle()
    }

    func closeFiles() async {
        await pane.browser.close()
        await settle()
    }

    /// Every view controller under the window split, each with its parent,
    /// in tree order: the shape a re-parent must give back.
    func controllerTree() -> [String] {
        var lines: [String] = []
        func walk(_ controller: NSViewController, depth: Int) {
            lines.append(String(repeating: "  ", count: depth) + "\(type(of: controller)) \(ObjectIdentifier(controller).hashValue)")
            controller.children.forEach { walk($0, depth: depth + 1) }
        }
        walk(split, depth: 0)
        return lines
    }

    /// Lets main-queue subscriptions and deferred positioning run, then lays out.
    func settle() async {
        for _ in 0 ..< 3 {
            await drainMainQueue()
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func close() {
        window.close()
    }

    static func findSurface(in view: NSView) -> Ghostty.SurfaceView? {
        if let surface = view as? Ghostty.SurfaceView { return surface }
        return view.subviews.lazy.compactMap(findSurface).first
    }
}

/// The terminal column's SwiftUI content, as the window's: the surface in its representable.
private struct SurfaceHost: View {
    let surface: Ghostty.SurfaceView

    var body: some View {
        GeometryReader { geometry in
            Ghostty.SurfaceRepresentable(view: surface, size: geometry.size)
        }
    }
}
