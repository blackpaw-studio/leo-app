import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Quick Open's keys and focus in a real window: real key events through `NSWindow.sendEvent`
/// reach the field before anything else can claim them, and the panel goes when the user
/// moves on (a click or the focus elsewhere) without taking the keys of the window with it.
@MainActor
struct LeoQuickOpenKeyTests {
    private struct Rig {
        let window: NSWindow
        let sidebar: NSTextField
        let host: NSView
        let editor: NSTextView
        let pane: LeoRowPane
        let presenter: LeoQuickOpenPresenter
        let revealed: Revealed
        let root: String
    }

    private final class Revealed { var paths: [String] = [] }

    private func makeRig(root: String) -> Rig {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = content
        let sidebar = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 400))
        let host = NSView(frame: NSRect(x: 200, y: 0, width: 600, height: 400))
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        host.addSubview(editor)
        content.addSubview(sidebar)
        content.addSubview(host)
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
        let revealed = Revealed()
        let cache = LeoQuickOpenFileCache(load: {
            LeoLoadedFileList(list: LeoFileList(paths: ["a.txt", "b.txt"], isTruncated: false), origin: .git)
        })
        let presenter = LeoQuickOpenPresenter(
            makeController: {
                let environment = LeoQuickOpenEnvironment.make(
                    pane: pane, scope: LeoQuickOpenScope(host: .local, path: root), machineName: "This Mac",
                    isHostOffline: { false }, reveal: { revealed.paths.append($0) })
                return LeoQuickOpenController(environment: environment, cache: cache)
            },
            hostView: { host })
        content.layoutSubtreeIfNeeded()
        return Rig(window: window, sidebar: sidebar, host: host, editor: editor, pane: pane, presenter: presenter, revealed: revealed, root: root)
    }

    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: code)!
    }

    private func click(at point: NSPoint, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func names(_ tabs: LeoEditorTabs?) -> [String] { tabs?.tabs.compactMap { $0.document?.displayName } ?? [] }

    /// Opens the panel with `query` typed, ready for a key.
    private func showPanel(_ rig: Rig, query: String) async throws -> LeoQuickOpenView {
        await rig.presenter.show()
        let panel = try #require(rig.presenter.panel)
        #expect(rig.window.firstResponder === panel.field.currentEditor(), "the field has the keys")
        panel.controller.setQuery(query)
        await panel.controller.settled()
        return panel
    }

    // MARK: - Real keys

    @Test
    func returnOptionReturnAndCommandReturnReachTheFieldFirst() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            _ = try sandbox.file("a.txt", "a")
            _ = try sandbox.file("b.txt", "b")
            let rig = makeRig(root: sandbox.root)
            rig.window.makeFirstResponder(rig.editor)

            var panel = try await showPanel(rig, query: "a.txt")
            rig.window.sendEvent(key(36, [], in: rig.window))
            await panel.pendingAction?.value
            #expect(names(rig.pane.tabs) == ["a.txt"], "↩ opens in the focused group")
            #expect(!rig.presenter.isPresented)

            panel = try await showPanel(rig, query: "b.txt")
            rig.window.sendEvent(key(36, [.option], in: rig.window))
            await panel.pendingAction?.value
            #expect(names(rig.pane.secondary) == ["b.txt"], "⌥↩ opens in the neighbour group")

            // AppKit offers ⌘-keys to the window's views as key equivalents (`NSApplication.sendEvent`
            // does it before `sendEvent`), so ⌘↩ goes the way it does there.
            panel = try await showPanel(rig, query: "a.txt")
            #expect(rig.window.performKeyEquivalent(with: key(36, [.command], in: rig.window)), "no other view claims ⌘↩ first")
            await panel.pendingAction?.value
            #expect(rig.revealed.paths == ["\(sandbox.root)/a.txt"], "⌘↩ reveals in Files")
            #expect(names(rig.pane.tabs) == ["a.txt"], "and opens nothing")
            await rig.pane.release()
        }
    }

    /// The main queue's next turn: where a deferred check of the focus has run.
    private func redraw() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    // MARK: - Leaving the panel

    @Test
    func theFocusMovingElsewhereDismissesWithoutTakingItBack() async throws {
        let rig = makeRig(root: "/w")
        rig.window.makeFirstResponder(rig.editor)
        await rig.presenter.show()
        #expect(rig.presenter.isPresented)

        rig.window.makeFirstResponder(rig.sidebar)
        await redraw()

        #expect(!rig.presenter.isPresented)
        #expect(rig.window.firstResponder === rig.sidebar.currentEditor() || rig.window.firstResponder === rig.sidebar,
                "the view the user moved to keeps the focus")
    }

    @Test
    func showingTwiceKeepsThePanelItsQueryAndTheFocus() async throws {
        let rig = makeRig(root: "/w")
        rig.window.makeFirstResponder(rig.editor)
        await rig.presenter.show()
        let panel = try #require(rig.presenter.panel)
        panel.controller.setQuery("a.t")
        await panel.controller.settled()

        await rig.presenter.show()
        await redraw()

        #expect(rig.presenter.isPresented, "⌘P with the panel up leaves it up")
        #expect(rig.presenter.panel === panel)
        #expect(panel.controller.query == "a.t")
        #expect(rig.window.firstResponder === panel.field.currentEditor())
    }

    @Test
    func refocusingTheFieldItselfKeepsThePanel() async throws {
        let rig = makeRig(root: "/w")
        await rig.presenter.show()
        let panel = try #require(rig.presenter.panel)

        rig.window.makeFirstResponder(panel.field)
        await redraw()

        #expect(rig.presenter.isPresented, "ending one edit of the field to start the next isn't leaving it")
        #expect(rig.window.firstResponder === panel.field.currentEditor())
    }

    @Test
    func aClickOutsideTheColumnDismissesAndRestoresTheFocusAsEscapeDoes() async throws {
        let rig = makeRig(root: "/w")
        rig.window.makeFirstResponder(rig.editor)
        await rig.presenter.show()

        let passed = rig.presenter.handleMouseDown(click(at: NSPoint(x: 100, y: 200), in: rig.window))

        #expect(passed != nil, "the click still reaches what was clicked")
        #expect(!rig.presenter.isPresented)
        #expect(rig.window.firstResponder === rig.editor)
    }

    @Test
    func aClickInsideThePanelKeepsItUp() async throws {
        let rig = makeRig(root: "/w")
        await rig.presenter.show()
        rig.host.layoutSubtreeIfNeeded()
        let panel = try #require(rig.presenter.panel)
        let center = panel.convert(NSPoint(x: panel.bounds.midX, y: panel.bounds.midY), to: nil)

        _ = rig.presenter.handleMouseDown(click(at: center, in: rig.window))

        #expect(rig.presenter.isPresented)
    }

    // MARK: - Window-wide keys

    @Test
    func commandAndOptionReturnAreOnlyTheFieldsWhileItHasFocus() async throws {
        let rig = makeRig(root: "/w")
        let cache = LeoQuickOpenFileCache(load: {
            LeoLoadedFileList(list: LeoFileList(paths: ["a.txt"], isTruncated: false), origin: .git)
        })
        let environment = LeoQuickOpenEnvironment.make(
            pane: rig.pane, scope: LeoQuickOpenScope(host: .local, path: "/w"), machineName: "This Mac",
            isHostOffline: { false }, reveal: { rig.revealed.paths.append($0) })
        let controller = LeoQuickOpenController(environment: environment, cache: cache)
        await controller.present()
        controller.setQuery("a.txt")
        await controller.settled()
        let panel = LeoQuickOpenView(controller: controller)
        rig.window.contentView?.addSubview(panel)
        rig.window.makeFirstResponder(rig.editor)

        let claimedElsewhere = panel.performKeyEquivalent(with: key(36, [.command], in: rig.window))
        await panel.pendingAction?.value

        #expect(!claimedElsewhere, "⌘↩ is Ghostty's while the editor has the focus")
        #expect(rig.revealed.paths.isEmpty)

        rig.window.makeFirstResponder(panel.field)
        let claimed = panel.performKeyEquivalent(with: key(36, [.command], in: rig.window))
        await panel.pendingAction?.value

        #expect(claimed)
        #expect(rig.revealed.paths == ["/w/a.txt"])
    }

    // MARK: - Table and model

    /// The model changes (`:5` empties the files at once) before the panel has refreshed its table,
    /// and the table, still holding the old count, asks for a row: it must get one, not an index
    /// past the end of the model's rows.
    @Test
    func theTableAsksForARowTheModelHasAlreadyDroppedAndGetsOne() async throws {
        let rig = makeRig(root: "/w")
        let cache = LeoQuickOpenFileCache(load: {
            LeoLoadedFileList(list: LeoFileList(paths: ["a.txt", "b.txt"], isTruncated: false), origin: .git)
        })
        let environment = LeoQuickOpenEnvironment.make(
            pane: rig.pane, scope: LeoQuickOpenScope(host: .local, path: "/w"), machineName: "This Mac",
            isHostOffline: { false }, reveal: { _ in })
        let controller = LeoQuickOpenController(environment: environment, cache: cache)
        await controller.present()
        await controller.settled()
        let panel = LeoQuickOpenView(controller: controller)
        let table = NSTableView()
        // What the table holds from its last reload, until the panel refreshes it.
        let countedByTable = panel.numberOfRows(in: table)
        #expect(countedByTable == 2)

        controller.setQuery(":5")
        #expect(controller.rows.isEmpty, "the model dropped its rows at once")

        for row in 0..<countedByTable {
            #expect(panel.tableView(table, viewFor: nil, row: row) != nil, "every row the table counted has a view")
        }
        await redraw()
        #expect(panel.numberOfRows(in: table) == 0, "the table catches up")
    }
}
