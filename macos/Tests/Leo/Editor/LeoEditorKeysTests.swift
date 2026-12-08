import AppKit
import Carbon.HIToolbox
import GhosttyKit
import Testing

@testable import Ghostty
@testable import LeoKit

private final class SplitRecorder: NSObject {
    var fired: [String] = []
    @objc func splitRight(_ sender: Any?) { fired.append("splitRight") }
}

/// The multi-cursor keys (engine M2, step 8; orchestrator decision 1): ⌘D
/// is the editor's Select Next Occurrence only while an editor tab holds the
/// keyboard, and Split Right everywhere else; ⌃⇧↑/↓ add a caret in the
/// editor's `keyDown` only, so a terminal still gets them. Through the
/// window and the surface, not the handlers.
@MainActor
struct LeoEditorKeysTests {
    private let window: NSWindow
    private let container: NSView
    private let textView: LeoEditorTextView

    init() {
        let (scrollView, textView) = LeoEditorTextView.make()
        let host = LeoEditorContentHostView(textScrollView: scrollView, textView: textView)
        let size = NSSize(width: 700, height: 400)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        // ARC owns it: the default would release it again on close.
        window.isReleasedWhenClosed = false
        container = NSView(frame: NSRect(origin: .zero, size: size))
        window.contentView = container
        host.frame = NSRect(x: 0, y: 0, width: size.width / 2, height: size.height)
        container.addSubview(host)
        host.layoutSubtreeIfNeeded()
        textView.load("foo bar foo\nbaz foo qux\nlast", keepingSelection: false)
        textView.isMultiCursorEnabled = true
        self.textView = textView
    }

    private func close() {
        window.contentView = nil
        window.close()
    }

    private var carets: [NSRange] { textView.multiCursor?.selection.carets.map(\.range) ?? [] }

    private func key(_ code: Int, _ characters: String, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: UInt16(code)
        ))
    }

    private func commandD() throws -> NSEvent { try key(kVK_ANSI_D, "d", [.command]) }

    private func arrow(up: Bool) throws -> NSEvent {
        let character = String(UnicodeScalar(up ? NSUpArrowFunctionKey : NSDownArrowFunctionKey)!)
        return try key(up ? kVK_UpArrow : kVK_DownArrow, character, [.control, .shift, .function, .numericPad])
    }

    // MARK: - ⌘D

    @Test func cmdDInEditorSelectsNext() throws {
        defer { close() }
        window.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: 1, length: 0))

        #expect(window.performKeyEquivalent(with: try commandD()))
        #expect(carets == [NSRange(location: 0, length: 3)])

        #expect(window.performKeyEquivalent(with: try commandD()))
        #expect(carets == [NSRange(location: 0, length: 3), NSRange(location: 8, length: 3)])
    }

    @Test func cmdDInAViewWithoutMultiCursorIsLeftToTheMenu() throws {
        defer { close() }
        textView.isMultiCursorEnabled = false
        window.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: 1, length: 0))

        #expect(!window.performKeyEquivalent(with: try commandD()))
        #expect(textView.selectedRange() == NSRange(location: 1, length: 0))
    }

    @Test func cmdDWithFilesFocusedUnchanged() throws {
        defer { close() }
        let files = NSOutlineView(frame: NSRect(x: 360, y: 0, width: 300, height: 300))
        container.addSubview(files)
        textView.setSelectedRange(NSRange(location: 1, length: 0))
        window.makeFirstResponder(files)

        // Nobody in the window claims it: the menu gets it (Split Right), as before.
        #expect(!window.performKeyEquivalent(with: try commandD()))
        #expect(textView.selectedRange() == NSRange(location: 1, length: 0))
        #expect(textView.cursorCount == 1)
    }

    @Test func cmdDWithTerminalFocusedSplits() throws {
        defer { close() }
        let recorder = SplitRecorder()
        let (surface, manager) = try terminalSurface(splitTarget: recorder)
        defer { withExtendedLifetime(manager) {} }
        textView.setSelectedRange(NSRange(location: 1, length: 0))
        window.makeFirstResponder(surface)

        #expect(window.performKeyEquivalent(with: try commandD()))

        #expect(recorder.fired == ["splitRight"])
        #expect(textView.selectedRange() == NSRange(location: 1, length: 0))
        #expect(textView.cursorCount == 1)
    }

    // MARK: - ⌃⇧↑/↓

    @Test func ctrlShiftUpAddsCaretAbove() throws {
        defer { close() }
        window.makeFirstResponder(textView)
        let below = (textView.string as NSString).range(of: "baz").location + 2
        textView.setSelectedRange(NSRange(location: below, length: 0))

        textView.keyDown(with: try arrow(up: true))

        #expect(carets == [NSRange(location: 2, length: 0), NSRange(location: below, length: 0)])
        #expect(textView.multiCursor?.selection.primary.head == 2)

        textView.keyDown(with: try arrow(up: false))

        let last = (textView.string as NSString).range(of: "last").location + 2
        #expect(carets.map(\.location) == [2, below, last])
        #expect(textView.multiCursor?.selection.primary.head == last)
    }

    @Test func ctrlShiftUpInTerminalReachesSurface() throws {
        defer { close() }
        let recorder = SplitRecorder()
        let (surface, manager) = try terminalSurface(splitTarget: recorder)
        defer { withExtendedLifetime(manager) {} }
        textView.setSelectedRange(NSRange(location: 14, length: 0))
        window.makeFirstResponder(surface)
        let event = try arrow(up: true)

        if !window.performKeyEquivalent(with: event) { window.firstResponder?.keyDown(with: event) }

        #expect(window.firstResponder === surface)
        #expect(textView.cursorCount == 1)
        #expect(textView.selectedRange() == NSRange(location: 14, length: 0))
    }

    // MARK: - Terminal

    /// A real surface of the app's Ghostty beside the editor, with a
    /// stand-in Split Right on ⌘D (the app's menu sync, for this window).
    private func terminalSurface(splitTarget: SplitRecorder) throws -> (Ghostty.SurfaceView, Ghostty.MenuShortcutManager) {
        let app = try #require((NSApp.delegate as? AppDelegate)?.ghostty.app, "needs the app's Ghostty.App")
        var config = Ghostty.SurfaceConfiguration()
        config.command = "/bin/cat"
        let surface = Ghostty.SurfaceView(app, baseConfig: config)
        surface.frame = NSRect(x: 360, y: 0, width: 300, height: 300)
        container.addSubview(surface)
        let item = NSMenuItem(title: "Split Right", action: #selector(SplitRecorder.splitRight(_:)), keyEquivalent: "d")
        item.keyEquivalentModifierMask = [.command]
        item.target = splitTarget
        let menu = NSMenu(title: "Test")
        menu.autoenablesItems = false
        menu.addItem(item)
        let manager = Ghostty.MenuShortcutManager()
        manager.registerFixedShortcut(item, physicalKeyCode: UInt16(kVK_ANSI_D))
        surface.leoFixedShortcuts = { [manager, menu] event in
            _ = menu
            return manager.performFixedShortcutMenuKeyEquivalent(with: event)
        }
        // The premise: ⌘D is a terminal binding (Ghostty's `new_split:right`).
        let event = try commandD()
        #expect(surface.surfaceModel?.keyIsBinding(event.ghosttyKeyEvent(GHOSTTY_ACTION_PRESS)) != nil)
        return (surface, manager)
    }
}
