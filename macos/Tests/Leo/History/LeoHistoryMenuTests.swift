import AppKit
import Carbon.HIToolbox
import GhosttyKit
import Testing

@testable import Ghostty
@testable import LeoKit

private final class Recorder: NSObject {
    var fired: [String] = []
    @objc func back(_ sender: Any?) { fired.append("back") }
}

/// Window ▸ Back and Forward (⌃⌘[ / ⌃⌘]).
@MainActor struct LeoHistoryMenuTests {
    private static let back = "goBackInLeoHistory:"
    private static let forward = "goForwardInLeoHistory:"
    /// A surface is freed a turn after its view goes, so an app made for one is
    /// kept for the life of the test process: freeing it first crashes the host.
    private static var apps: [Ghostty.App] = []

    @Test func theWindowMenuHasBothItemsWithTheirShortcuts() throws {
        let document = try XMLDocument(contentsOf: LeoMenuXib.xibURL)
        let titles = try document.nodes(forXPath: "//menuItem[@title='Window']/menu/items/menuItem/@title").compactMap(\.stringValue)
        let selectRow = try #require(titles.firstIndex(of: "Select Row"))
        #expect(Array(titles[(selectRow + 1)...].prefix(3)) == ["Back", "Forward", "Jump to Next Needing Attention"])
        #expect(try LeoMenuXib.titles(forAction: Self.back) == ["Back"])
        #expect(try LeoMenuXib.titles(forAction: Self.forward) == ["Forward"])
        let shortcuts = try LeoMenuXib.shortcuts()
        #expect(shortcuts.filter { $0.shortcut == "⌃⌘[" }.map(\.action) == [Self.back], "and no other item uses it")
        #expect(shortcuts.filter { $0.shortcut == "⌃⌘]" }.map(\.action) == [Self.forward], "and no other item uses it")
    }

    @Test func eachItemIsEnabledExactlyWhenItsButtonIs() {
        let destination = LeoHistoryDestination(item: .inbox, title: "Inbox")
        let back = #selector(TerminalController.goBackInLeoHistory(_:))
        let forward = #selector(TerminalController.goForwardInLeoHistory(_:))
        let onlyBack = LeoHistoryButtons(back: destination, forward: nil)
        let onlyForward = LeoHistoryButtons(back: nil, forward: destination)

        #expect(LeoHistoryMenu.isEnabled(back, buttons: onlyBack) == true)
        #expect(LeoHistoryMenu.isEnabled(forward, buttons: onlyBack) == false)
        #expect(LeoHistoryMenu.isEnabled(back, buttons: onlyForward) == false)
        #expect(LeoHistoryMenu.isEnabled(forward, buttons: onlyForward) == true)
        #expect(LeoHistoryMenu.isEnabled(back, buttons: nil) == false)
        #expect(LeoHistoryMenu.isEnabled(#selector(TerminalController.selectNextLeoRow(_:)), buttons: onlyBack) == nil)
    }

    /// The terminal holds the keyboard and the user's config binds ⌃⌘[ itself.
    @Test func aFocusedTerminalThatBindsTheKeyStillGoesBack() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-history-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("config")
        try "keybind = ctrl+super+[=text:x\n".write(to: file, atomically: true, encoding: .utf8)
        let app = Ghostty.App(configPath: file.path)
        try #require(app.readiness == .ready, "the Ghostty app didn't load its config")
        Self.apps.append(app)
        var configuration = Ghostty.SurfaceConfiguration()
        configuration.command = "/bin/cat"
        let surface = Ghostty.SurfaceView(try #require(app.app), baseConfig: configuration)

        let recorder = Recorder()
        let item = NSMenuItem(title: "Back", action: #selector(Recorder.back(_:)), keyEquivalent: "[")
        item.keyEquivalentModifierMask = [.control, .command]
        item.target = recorder
        let menu = NSMenu(title: "Window")
        menu.autoenablesItems = false
        menu.addItem(item)
        let manager = Ghostty.MenuShortcutManager()
        manager.reset()
        LeoHistoryMenu.sync(back: item, forward: nil, manager: manager)
        surface.leoFixedShortcuts = { [manager] event in manager.performFixedShortcutMenuKeyEquivalent(with: event) }
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.control, .command], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "[", isARepeat: false,
            keyCode: UInt16(kVK_ANSI_LeftBracket)
        ))
        #expect(surface.surfaceModel?.keyIsBinding(event.ghosttyKeyEvent(GHOSTTY_ACTION_PRESS)) != nil, "the config binds the key")

        #expect(surface.performKeyEquivalent(with: event))

        #expect(recorder.fired == ["back"])
    }

    /// ⌃⌘[ is no Ghostty binding, so a dimmed item would leave the key to come
    /// back to the terminal, where it is Escape.
    @Test func aDimmedBackKeepsTheKeyFromTheTerminal() throws {
        let app = try #require((NSApp.delegate as? AppDelegate)?.ghostty.app, "needs the app's Ghostty.App")
        var configuration = Ghostty.SurfaceConfiguration()
        configuration.command = "/bin/cat"
        let surface = Ghostty.SurfaceView(app, baseConfig: configuration)
        let recorder = Recorder()
        let item = NSMenuItem(title: "Back", action: #selector(Recorder.back(_:)), keyEquivalent: "[")
        item.keyEquivalentModifierMask = [.control, .command]
        item.target = recorder
        item.isEnabled = false
        let menu = NSMenu(title: "Window")
        menu.autoenablesItems = false
        menu.addItem(item)
        let manager = Ghostty.MenuShortcutManager()
        manager.reset()
        LeoHistoryMenu.sync(back: item, forward: nil, manager: manager)
        surface.leoFixedShortcuts = { [manager] event in manager.performFixedShortcutMenuKeyEquivalent(with: event) }
        surface.leoReservedShortcuts = { [manager] event in manager.isReservedShortcut(event) }
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.control, .command], timestamp: 1, windowNumber: 0,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "[", isARepeat: false,
            keyCode: UInt16(kVK_ANSI_LeftBracket)
        ))

        // Claimed on the first pass, so AppKit never sends it round again.
        #expect(surface.performKeyEquivalent(with: event))

        #expect(recorder.fired.isEmpty)
    }
}
