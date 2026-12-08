import AppKit
import Carbon.HIToolbox
import GhosttyKit
import Testing

@testable import Ghostty

private final class Recorder: NSObject {
    var fired: [String] = []
    @objc func search(_ sender: Any?) { fired.append("search") }
    @objc func hideFindBar(_ sender: Any?) { fired.append("hideFindBar") }
}

/// ⇧⌘F reaches Search in Workspace from the terminal and from the editor's find bar, although
/// Ghostty binds `end_search` to it by default. Checked on the live menu after the shortcut sync,
/// not on the static xib.
@MainActor struct LeoNavigationMenuShortcutTests {
    private let recorder = Recorder()
    private let search: NSMenuItem
    private let hideFindBar: NSMenuItem
    private let manager = Ghostty.MenuShortcutManager()
    private let menu = NSMenu(title: "Test")  // items hold their menu weakly

    init() {
        search = NSMenuItem(title: "Search in Workspace…", action: #selector(Recorder.search(_:)), keyEquivalent: "F")
        search.keyEquivalentModifierMask = [.command, .shift]
        // What the `end_search` sync did to Hide Find Bar: the same shortcut, the same physical key.
        hideFindBar = NSMenuItem(title: "Hide Find Bar", action: #selector(Recorder.hideFindBar(_:)), keyEquivalent: "f")
        hideFindBar.keyEquivalentModifierMask = [.command, .shift]
        search.target = recorder
        hideFindBar.target = recorder
        menu.autoenablesItems = false
        menu.addItem(search)
        menu.addItem(hideFindBar)
        manager.reset()
        manager.registerFixedShortcut(hideFindBar, physicalKeyCode: UInt16(kVK_ANSI_F))
        LeoSearchMenuShortcut.sync(search: search, hideFindBar: hideFindBar, manager: manager)
    }

    private func key(_ code: Int, _ characters: String, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
            context: nil, characters: characters, charactersIgnoringModifiers: characters.lowercased(),
            isARepeat: false, keyCode: UInt16(code)
        ))
    }

    @Test func shiftCommandFOnATerminalBindingGoesToSearchInWorkspace() throws {
        let handled = manager.performGhosttyBindingMenuKeyEquivalent(with: try key(kVK_ANSI_F, "F", [.command, .shift]))

        #expect(handled, "the menu takes the key, so the surface does not run end_search itself")
        #expect(recorder.fired == ["search"])
    }

    @Test func hideFindBarHoldsNoShortcut() {
        #expect(hideFindBar.keyEquivalent.isEmpty)
        #expect(search.keyEquivalent.lowercased() == "f")
        #expect(search.keyEquivalentModifierMask == [.command, .shift])
    }

    @Test func escapeIsLeftToTheSurfaceSoTheTerminalSearchBarStillCloses() throws {
        #expect(!manager.performGhosttyBindingMenuKeyEquivalent(with: try key(kVK_Escape, "\u{1b}", [])))
        #expect(recorder.fired.isEmpty)
    }

    // MARK: Through the surface

    /// A real surface of the app's Ghostty, as a terminal holding the keyboard, with this suite's
    /// manager standing in for the app's menu.
    private func terminalSurface() throws -> Ghostty.SurfaceView {
        let app = try #require((NSApp.delegate as? AppDelegate)?.ghostty.app, "needs the app's Ghostty.App")
        var config = Ghostty.SurfaceConfiguration()
        config.command = "/bin/cat"
        let surface = Ghostty.SurfaceView(app, baseConfig: config)
        surface.leoFixedShortcuts = { [manager] event in manager.performFixedShortcutMenuKeyEquivalent(with: event) }
        return surface
    }

    @Test func shiftCommandFInATerminalReachesSearchEvenThoughEndSearchIsPerformable() throws {
        let surface = try terminalSurface()
        let event = try key(kVK_ANSI_F, "F", [.command, .shift])
        // The premise: Ghostty's default end_search on ⇧⌘F is a performable binding, which the
        // surface runs itself instead of offering to the menu.
        let flags = try #require(surface.surfaceModel?.keyIsBinding(event.ghosttyKeyEvent(GHOSTTY_ACTION_PRESS)))
        #expect(flags.contains(.performable))

        #expect(surface.performKeyEquivalent(with: event))

        #expect(recorder.fired == ["search"])
    }

    @Test func escapeInATerminalStaysWithTheSurface() throws {
        let surface = try terminalSurface()

        _ = surface.performKeyEquivalent(with: try key(kVK_Escape, "\u{1b}", []))

        #expect(recorder.fired.isEmpty)
    }
}
