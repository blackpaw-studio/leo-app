import AppKit
import Testing

@testable import Ghostty

/// The Edit ▸ Find items of the app's real main menu, sent through the
/// responder chain the way a click sends them (target nil, from the item),
/// reach the focused editor's find bar. `LeoFindBarRoutingTests` calls the
/// text view's methods directly; this proves the menu's own selectors and
/// enabling land on them.
@MainActor
struct LeoFindMenuRoutingTests {
    private struct Rig {
        let window: NSWindow
        let textView: LeoEditorTextView
        let bar: LeoFindBar
    }

    private func rig(text: String = "foo bar foo") throws -> Rig {
        let (scrollView, textView) = LeoEditorTextView.make()
        let host = LeoEditorContentHostView(textScrollView: scrollView, textView: textView)
        let size = NSSize(width: 700, height: 400)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        window.makeKeyAndOrderFront(nil)
        textView.load(text, keepingSelection: false)
        window.makeFirstResponder(textView)
        return Rig(window: window, textView: textView, bar: try #require(host.findBar))
    }

    /// An item of the live main menu's Find submenu, by title.
    private func findItem(_ title: String) throws -> NSMenuItem {
        func walk(_ menu: NSMenu?) -> [NSMenuItem] {
            (menu?.items ?? []).flatMap { [$0] + walk($0.submenu) }
        }
        let findMenu = try #require(walk(NSApp.mainMenu).first { $0.title == "Find" && $0.hasSubmenu }?.submenu, "no Find submenu in the main menu")
        // The xib spells Find's ellipsis as three dots, a menu update may use "…".
        let wanted = [title, title.replacingOccurrences(of: "...", with: "…")]
        return try #require(findMenu.items.first { wanted.contains($0.title) }, "no \(title) item in the Find menu")
    }

    /// The first responder in the chain from `start` that implements `item`'s action.
    private func target(of action: Selector, from start: NSResponder?) -> NSResponder? {
        sequence(first: start, next: { $0?.nextResponder }).compactMap { $0 }.first { $0.responds(to: action) }
    }

    @Test func theFindMenuItemShowsTheBarThroughTheResponderChain() throws {
        let rig = try rig()
        defer { rig.window.close() }
        let item = try findItem("Find...")
        #expect(!rig.bar.isShown)
        let action = try #require(item.action)
        let responder = try #require(target(of: action, from: rig.window.firstResponder), "nothing in the chain answers \(action)")
        #expect(responder === rig.textView, "the editor is not the first to answer; \(type(of: responder)) is")
        #expect(rig.textView.validateMenuItem(item), "the editor leaves Find disabled")

        #expect(rig.textView.tryToPerform(action, with: item))

        #expect(rig.bar.isShown)
    }

    @Test func findNextAndPreviousStepThroughTheBarFromTheMenu() async throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.find(nil)
        rig.bar.queryField.stringValue = "foo"
        rig.bar.queryChanged()
        await rig.bar.settled()
        rig.window.makeFirstResponder(rig.textView)

        let next = try findItem("Find Next")
        #expect(rig.textView.validateMenuItem(next))
        #expect(rig.textView.tryToPerform(try #require(next.action), with: next))
        #expect(rig.textView.selectedRange() == NSRange(location: 0, length: 3))
        #expect(rig.textView.tryToPerform(try #require(next.action), with: next))
        #expect(rig.textView.selectedRange() == NSRange(location: 8, length: 3))

        let previous = try findItem("Find Previous")
        #expect(rig.textView.tryToPerform(try #require(previous.action), with: previous))
        #expect(rig.textView.selectedRange() == NSRange(location: 0, length: 3))
    }

    @Test func useSelectionForFindFillsTheQueryFromTheMenu() throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.setSelectedRange(NSRange(location: 4, length: 3))
        let item = try findItem("Use Selection for Find")
        #expect(rig.textView.validateMenuItem(item))

        #expect(rig.textView.tryToPerform(try #require(item.action), with: item))

        #expect(rig.bar.queryField.stringValue == "bar")
    }

    @Test func hideFindBarFromTheMenuClosesIt() throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.find(nil)
        let item = try findItem("Hide Find Bar")
        #expect(rig.textView.validateMenuItem(item))

        #expect(rig.textView.tryToPerform(try #require(item.action), with: item))

        #expect(!rig.bar.isShown)
    }

    /// The menu has no separate Find and Replace item: the bar's replace row
    /// opens with Find.
    @Test func theFindMenuHasNoSeparateReplaceItem() throws {
        let findMenu = try findItem("Find...").menu
        #expect(findMenu?.items.contains { $0.title.localizedCaseInsensitiveContains("replace") } == false)
    }
}
