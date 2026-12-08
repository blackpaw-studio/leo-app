import AppKit
import Carbon.HIToolbox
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
}
