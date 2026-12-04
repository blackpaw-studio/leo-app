import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// B-504: a right click on an agent in a tiles, chips or focus section must open
/// that agent's menu. Each grid section is one list row holding every tile, so
/// the menu has to come from the tile under the pointer, not from the row.
/// Each tile's menu is asked for the click (`menu(for:)`) and driven through
/// its Attach item, which names the agent it acts on.
@MainActor @Suite(.serialized)
struct LeoGridContextMenuTests {
    @Test(arguments: ["tiles", "chips", "focus"])
    func rightClickingEachGridAgentOpensThatAgentsMenu(style: String) async throws {
        let names = ["a", "b", "c", "d"]
        let harness = try await GridMenuHarness(style: style, names: names)
        defer { harness.close() }

        for name in names {
            let attached = try harness.attachFromContextMenu(onTileOf: name)
            #expect(attached == name, "right click on \(name) in a \(style) section opened \(attached ?? "no one")'s menu")
        }
    }

    /// B-512: macOS 13.0–14.3 has no `NSHostingMenu`, so each tile pops up a
    /// hand-built menu. Forced here through the availability seam.
    @Test(arguments: ["tiles", "chips", "focus"])
    func rightClickingEachGridAgentOpensThatAgentsMenuWithoutHostingMenus(style: String) async throws {
        let names = ["a", "b", "c", "d"]
        let harness = try await GridMenuHarness(style: style, names: names, usesHostedMenu: false)
        defer { harness.close() }

        for name in names {
            let attached = try harness.attachFromContextMenu(onTileOf: name)
            #expect(attached == name, "right click on \(name) in a \(style) section opened \(attached ?? "no one")'s menu")
        }
    }

    /// B-512 characterization: the commands of a tile's hosted menu, pinned
    /// before the menu was rebuilt from one source of data, and still the same
    /// after.
    @Test func hostedMenuKeepsItsCommands() async throws {
        guard #available(macOS 14.4, *) else { return }
        let harness = try await GridMenuHarness(style: "tiles", names: ["a", "b"])
        defer { harness.close() }

        let (hosted, _) = try harness.menuOutlines(onTileOf: "a")
        #expect(hosted == [
            "Attach [on]", "Open in New Window [on]", "New Agent in Worktree… [off]", "Start [off]", "Stop [on]", "Restart [on]",
            "Set Template [on]", "  t1 [on]", "  t2 [on]",
            "Rename… [on]", "View Logs [on]", "Browse Files [on]", "Reveal Workspace in Finder [off]", "Copy Workspace Path [off]",
            "Open Browser [on]",
            "Move to Section [on]", "  Grid [off, checked]", "  ---", "  New Section… [on]", "  Remove from Section [on]",
            "---", "Delete… [on]",
        ])
    }

    /// The hand-built menu offers what the hosted one does, in the same order,
    /// so a macOS 13.0–14.3 user loses no command.
    @Test func handBuiltMenuMatchesTheHostedMenu() async throws {
        guard #available(macOS 14.4, *) else { return }
        let harness = try await GridMenuHarness(style: "tiles", names: ["a", "b"], currentTemplate: "t1")
        defer { harness.close() }

        let (hosted, native) = try harness.menuOutlines(onTileOf: "a")
        #expect(native == hosted)
        #expect(hosted.contains("  t1 [on, checked]"), "the current template isn't checked: \(hosted)")
        #expect(hosted.contains("  Grid [off, checked]"), "the current section isn't checked: \(hosted)")
    }
}

// MARK: - Harness

@MainActor private final class GridMenuHarness {
    let model: LeoSidebarModel
    let window: NSWindow
    let actions: LeoAgentActions
    private var attaches: [String] = []

    init(style: String, names: [String], usesHostedMenu: Bool = true, currentTemplate: String? = nil) async throws {
        let rows = names.map {
            LeoAgentRow(host: .local, name: $0, template: $0 == "a" ? currentTemplate : nil, status: .running, activity: .idle, actionDetail: nil)
        }
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: "s1", name: "Grid", density: .tiles, styleRaw: style, agents: names)
        ])
        let store = LeoInMemorySidebarPreferencesStore(.init(sectionsMigratedHosts: [.local]))
        model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(rows: rows, connectivity: .connected, generation: 1), preferencesStore: store)
        model.receiveSectionLayout(layout, for: .local)
        let actions = LeoAgentActions(
            clients: FakeMachineClients(daemon: GridMenuDaemon()), cli: .recordingForTests(templates: ["t1", "t2"]), model: model,
            processRunner: LeoRecordingTemplateRunner(), refresh: {})
        actions.loadTemplates(for: .local)
        self.actions = actions
        window = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: 320, height: 480), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: LeoSidebarView(model: model, windowID: LeoWindowID(), actions: actions, terminals: LeoWindowTerminals())
                .environment(\.leoUsesHostedMenu, usesHostedMenu))
        window.orderFront(nil)
        model.attachRequested = { [weak self] row, _, _ in self?.attaches.append(row.name) }
        try await Self.settle { names.allSatisfy { self.handle(for: $0) != nil } && actions.templateList(for: .local).isLoaded }
        try #require(actions.templateList(for: .local).isLoaded, "the template list never loaded")
        try #require(names.allSatisfy { handle(for: $0) != nil }, "the \(style) section never laid out every agent")
    }

    func close() { window.close() }

    /// Right-clicks the center of `name`'s tile: the menu that click opens (the
    /// one tile menu that claims it; its local event monitor takes the click
    /// before the list sees it), activated through its Attach item.
    /// Returns the agent that attached.
    func attachFromContextMenu(onTileOf name: String) throws -> String? {
        let event = try rightClick(onTileOf: name)
        let menus = Self.views(LeoSecondaryClickMenuView.self, in: window.contentView).compactMap { $0.menu(for: event) }
        try #require(menus.count == 1, "\(menus.count) context menus claim the right click on \(name)'s tile")
        let index = menus[0].indexOfItem(withTitle: "Attach")
        try #require(index >= 0, "the menu has no Attach item")
        attaches.removeAll()
        menus[0].performActionForItem(at: index)
        return attaches.last
    }

    /// The outline of the menu a right click on `name`'s tile opens, as the
    /// hosted menu draws it and as the hand-built one does.
    func menuOutlines(onTileOf name: String) throws -> (hosted: [String], native: [String]) {
        let event = try rightClick(onTileOf: name)
        let view = try #require(Self.views(LeoSecondaryClickMenuView.self, in: window.contentView).first { $0.menu(for: event) != nil })
        view.usesHostedMenu = true
        let hosted = try #require(view.menu(for: event))
        view.usesHostedMenu = false
        let native = try #require(view.menu(for: event))
        return (Self.outline(hosted), Self.outline(native))
    }

    private static func outline(_ menu: NSMenu, depth: Int = 0) -> [String] {
        menu.items.flatMap { item -> [String] in
            let line = String(repeating: "  ", count: depth)
                + (item.isSeparatorItem ? "---" : "\(item.title) [\(item.isEnabled ? "on" : "off")\(item.state == .on ? ", checked" : "")]")
            return [line] + (item.submenu.map { outline($0, depth: depth + 1) } ?? [])
        }
    }

    private func rightClick(onTileOf name: String) throws -> NSEvent {
        let tile = try #require(handle(for: name))
        let rect = tile.convert(tile.bounds, to: nil)
        return try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: NSPoint(x: rect.midX, y: rect.midY), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func handle(for name: String) -> LeoSidebarDragHandleView? {
        let id = LeoAgentRow.ID(host: .local, name: name)
        return Self.views(LeoSidebarDragHandleView.self, in: window.contentView).first { $0.item == .item(.agent(id)) }
    }

    private static func settle(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    private static func views<View: NSView>(_ type: View.Type, in view: NSView?) -> [View] {
        guard let view else { return [] }
        return (view as? View).map { [$0] } ?? view.subviews.flatMap { views(type, in: $0) }
    }
}

private struct GridMenuDaemon: LeoDaemonClient {
    func listAgents() async throws -> [LeoAgent] { [] }
    func spawn(_ request: LeoSpawnRequest) async throws -> LeoAgent { throw LeoDaemonError.transport("unused") }
    func start(_ name: String) async throws { throw LeoDaemonError.transport("unused") }
    func stop(_ name: String, wakeOnMessage: Bool?) async throws { throw LeoDaemonError.transport("unused") }
    func restart(_ name: String) async throws -> LeoAgent { throw LeoDaemonError.transport("unused") }
    func reset(_ name: String) async throws { throw LeoDaemonError.transport("unused") }
    func setTemplate(_ name: String, template: String) async throws { throw LeoDaemonError.transport("unused") }
    func rename(_ name: String, newName: String) async throws -> LeoAgent { throw LeoDaemonError.transport("unused") }
    func delete(_ name: String, force: Bool?, deleteBranch: Bool?) async throws { throw LeoDaemonError.transport("unused") }
    func deletePlan(_ name: String) async throws -> LeoDeletePlan { throw LeoDaemonError.transport("unused") }
    func logs(_ name: String, lines: Int?) async throws -> String { throw LeoDaemonError.transport("unused") }
}

