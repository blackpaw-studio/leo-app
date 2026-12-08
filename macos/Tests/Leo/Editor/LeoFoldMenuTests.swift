import AppKit
import Carbon.HIToolbox
import GhosttyKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Editor ▸ Code Folding (engine M2, plan step 5): Fold ⌥⌘[ and Unfold ⌥⌘]
/// act on the block at the caret, Fold All and Unfold All on the whole text.
/// They work only while an editor tab has the keyboard.
@MainActor
struct LeoFoldMenuTests {
    // MARK: Menu

    @Test func codeFoldingMenuHoldsTheFourCommandsAndTwoShortcuts() throws {
        let document = try XMLDocument(contentsOf: LeoMenuXib.xibURL)
        let items = try document.nodes(forXPath: "//menu[@title='Code Folding']/items/menuItem")
            .compactMap { ($0 as? XMLElement)?.attribute(forName: "title")?.stringValue ?? "" }
        #expect(items == ["Fold", "Unfold", "", "Fold All", "Unfold All"])

        let xib = try LeoMenuXib.shortcuts()
        for (action, shortcut) in [("foldLeoEditorBlock:", "⌥⌘["), ("unfoldLeoEditorBlock:", "⌥⌘]")] {
            #expect(xib.filter { $0.shortcut == shortcut }.map(\.action) == [action], "\(shortcut) belongs to \(action) alone")
        }
        // Fold All and Unfold All are menu only.
        for action in ["foldAllLeoEditorBlocks:", "unfoldAllLeoEditorBlocks:"] {
            #expect(xib.filter { $0.action == action }.isEmpty)
            #expect(try LeoMenuXib.titles(forAction: action).count == 1)
        }
    }

    // MARK: Availability

    /// A pane and a field beside it, in a window: focus can be in the editor or outside it.
    private struct Hosted {
        let window: NSWindow
        let pane: LeoEditorPaneViewController
        let outside: NSTextField

        func close() {
            window.contentView = nil
            window.close()
        }
    }

    private func hostedPane() -> Hosted {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 440), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() })
        let pane = LeoEditorPaneViewController(model: model)
        let outside = NSTextField(frame: NSRect(x: 0, y: 400, width: 200, height: 24))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 440))
        pane.view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        container.addSubview(pane.view)
        container.addSubview(outside)
        window.contentView = container
        return Hosted(window: window, pane: pane, outside: outside)
    }

    @Test func validatedOnlyForFocusedEditor() {
        let hosted = hostedPane()
        defer { hosted.close() }

        #expect(!hosted.pane.canFold, "nothing focused")
        hosted.window.makeFirstResponder(hosted.pane.textView)
        #expect(hosted.pane.canFold)
        hosted.window.makeFirstResponder(hosted.outside)
        #expect(!hosted.pane.canFold, "focus left the editor")
    }

    // MARK: At the caret

    @Test func foldAndUnfoldActOnTheBlockAtTheCaret() async {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        // In the body of `f()` (lines 5–9, 0-based).
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 7) + 4, length: 0))

        await rig.controller.foldAtCaret()
        #expect(rig.isFolded(5))
        #expect(!rig.isFolded(1))

        // The caret stepped to the header's end; Unfold opens that fold.
        rig.controller.unfoldAtCaret()
        #expect(!rig.isFolded(5))
    }

    // MARK: Keys

    private func key(_ code: Int, _ characters: String) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .option], timestamp: 1, windowNumber: 0,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: UInt16(code)
        ))
    }

    /// The fold shortcut belongs to the editor: a terminal holding the keyboard
    /// neither takes ⌥⌘[ as one of its own bindings nor lets the menu fold the editor.
    @Test func foldKeyNotClaimedWhileTerminalFocused() throws {
        let app = try #require((NSApp.delegate as? AppDelegate)?.ghostty.app, "needs the app's Ghostty.App")
        var config = Ghostty.SurfaceConfiguration()
        config.command = "/bin/cat"
        let surface = Ghostty.SurfaceView(app, baseConfig: config)
        let event = try key(kVK_ANSI_LeftBracket, "[")
        #expect(surface.surfaceModel?.keyIsBinding(event.ghosttyKeyEvent(GHOSTTY_ACTION_PRESS)) == nil, "unbound in Ghostty")

        let recorder = FoldRecorder()
        let menu = NSMenu(title: "Test")
        // The item's enabled state is what the editor's validation says it is.
        menu.autoenablesItems = false
        let item = NSMenuItem(title: "Fold", action: #selector(FoldRecorder.fold(_:)), keyEquivalent: "[")
        item.keyEquivalentModifierMask = [.command, .option]
        item.target = recorder
        menu.addItem(item)

        let hosted = hostedPane()
        defer { hosted.close() }
        let (window, pane) = (hosted.window, hosted.pane)
        // The terminal holds the keyboard: the editor does not.
        window.makeFirstResponder(hosted.outside)

        #expect(!surface.performKeyEquivalent(with: event))
        item.isEnabled = pane.canFold
        // A disabled item may still swallow its key; it must not run.
        _ = menu.performKeyEquivalent(with: event)
        #expect(recorder.folds == 0)

        window.makeFirstResponder(pane.textView)
        item.isEnabled = pane.canFold
        #expect(menu.performKeyEquivalent(with: event))
        #expect(recorder.folds == 1)
    }
}

private final class FoldRecorder: NSObject {
    var folds = 0
    @objc func fold(_ sender: Any?) { folds += 1 }
}
