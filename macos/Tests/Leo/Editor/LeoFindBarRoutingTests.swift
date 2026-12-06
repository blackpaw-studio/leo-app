import AppKit
import Testing

@testable import Ghostty

/// ⌘F, ⌘G and Hide Find Bar reach the editor's own bar, not NSTextFinder.
@MainActor
struct LeoFindBarRoutingTests {
    private struct Rig {
        let window: NSWindow
        let host: LeoEditorContentHostView
        let textView: LeoEditorTextView
        let bar: LeoFindBar
    }

    private func rig(text: String = "foo bar foo baz foo") throws -> Rig {
        let (scrollView, textView) = LeoEditorTextView.make()
        let host = LeoEditorContentHostView(textScrollView: scrollView, textView: textView)
        let size = NSSize(width: 700, height: 400)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        // ARC owns it: the default would release it again on close.
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        window.makeKeyAndOrderFront(nil)
        textView.load(text, keepingSelection: false)
        window.makeFirstResponder(textView)
        return Rig(window: window, host: host, textView: textView, bar: try #require(host.findBar))
    }

    private func search(_ text: String, in rig: Rig, regex: Bool = false) async {
        rig.bar.queryField.stringValue = text
        rig.bar.regexButton.state = regex ? .on : .off
        rig.bar.queryChanged()
        await rig.bar.settled()
    }

    @Test func findShowsTheBarAndFocusesItsField() throws {
        let rig = try rig()
        defer { rig.window.close() }
        #expect(!rig.bar.isShown)

        rig.textView.find(nil)

        #expect(rig.bar.isShown)
        #expect(rig.window.firstResponder === rig.bar.queryField.currentEditor())
        #expect(!rig.textView.usesFindBar)
    }

    @Test func nextMatchFromTheFieldSelectsTheNextMatch() async throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.find(nil)
        await search("foo", in: rig)

        let editor = try #require(rig.bar.queryField.currentEditor())
        let owner = try #require(LeoFindableTextView.owner(of: editor))
        #expect(owner === rig.textView)

        owner.findNext(nil)
        #expect(rig.textView.selectedRange() == NSRange(location: 0, length: 3))
        owner.findNext(nil)
        #expect(rig.textView.selectedRange() == NSRange(location: 8, length: 3))
        owner.findPrevious(nil)
        #expect(rig.textView.selectedRange() == NSRange(location: 0, length: 3))
        #expect(rig.bar.countLabel.stringValue == "1 of 3")
    }

    @Test func hideFindBarIsLiveOnlyWhileTheBarIsUp() throws {
        let rig = try rig()
        defer { rig.window.close() }
        let item = NSMenuItem(title: "Hide Find Bar", action: #selector(LeoFindableTextView.findHide(_:)), keyEquivalent: "")
        #expect(!rig.textView.validateMenuItem(item))

        rig.textView.find(nil)
        #expect(rig.textView.validateMenuItem(item))

        rig.textView.findHide(nil)
        #expect(!rig.bar.isShown)
        #expect(!rig.textView.validateMenuItem(item))
        #expect(rig.window.firstResponder === rig.textView)
    }

    @Test func matchesAreHighlightedByTheOverlay() async throws {
        let rig = try rig()
        defer { rig.window.close() }
        rig.textView.find(nil)
        await search("foo", in: rig)

        #expect(rig.bar.highlightedRanges == rig.bar.matches)
        #expect(rig.bar.matches.count == 3)
        rig.textView.findHide(nil)
        #expect(rig.bar.highlightedRanges.isEmpty)
    }

    @Test func replaceAllIsOneUndo() async throws {
        let rig = try rig()
        defer { rig.window.close() }
        // One undo per event would hide a replace-all that registers several.
        rig.textView.documentUndoManager.groupsByEvent = false
        rig.textView.find(nil)
        await search("foo", in: rig)
        rig.bar.replaceField.stringValue = "qux"

        rig.bar.replaceAll(nil)
        #expect(rig.textView.string == "qux bar qux baz qux")

        rig.textView.undo(nil)
        #expect(rig.textView.string == "foo bar foo baz foo")
        #expect(!rig.textView.documentUndoManager.canUndo)
    }

    @Test func replaceAllOfALineStartPrefixesEveryLine() async throws {
        let rig = try rig(text: "a\nb")
        defer { rig.window.close() }
        rig.textView.find(nil)
        await search("^", in: rig, regex: true)
        rig.bar.replaceField.stringValue = "> "

        rig.bar.replaceAll(nil)

        #expect(rig.textView.string == "> a\n> b")
    }

    @Test func nextStepsPastAnEmptyMatchTheSelectionIsOn() async throws {
        let rig = try rig(text: "a\nb\nc")
        defer { rig.window.close() }
        rig.textView.find(nil)
        await search("^", in: rig, regex: true)
        rig.textView.setSelectedRange(NSRange(location: 0, length: 0))

        rig.bar.findNext()
        #expect(rig.textView.selectedRange() == NSRange(location: 2, length: 0))
        rig.bar.findNext()
        #expect(rig.textView.selectedRange() == NSRange(location: 4, length: 0))
        rig.bar.findPrevious()
        #expect(rig.textView.selectedRange() == NSRange(location: 2, length: 0))
    }

    @Test func nextAfterAReplaceSkipsTheReplacementItself() async throws {
        let rig = try rig(text: "a b a")
        defer { rig.window.close() }
        rig.textView.find(nil)
        await search("a", in: rig)
        rig.bar.replaceField.stringValue = "aa"
        rig.textView.setSelectedRange(NSRange(location: 0, length: 1))

        rig.bar.replaceCurrent(nil)
        // It steps on to the next match by itself, once the new search lands.
        await rig.bar.settled()

        #expect(rig.textView.string == "aa b a")
        // The next match is the old second "a", not the second half of "aa".
        #expect(rig.textView.selectedRange() == NSRange(location: 5, length: 1))
    }

    @Test func theCaretSitsAfterAReplacement() async throws {
        let rig = try rig(text: "xay")
        defer { rig.window.close() }

        rig.textView.replace([NSRange(location: 1, length: 1)], with: ["QQQ"])

        #expect(rig.textView.selectedRange() == NSRange(location: 4, length: 0))
    }

    @Test func regexReplacementUsesCaptureGroups() async throws {
        let rig = try rig(text: "a1 b2")
        defer { rig.window.close() }
        rig.textView.find(nil)
        await search(#"([a-z])(\d)"#, in: rig, regex: true)
        rig.bar.replaceField.stringValue = "$2$1"

        rig.bar.replaceAll(nil)

        #expect(rig.textView.string == "1a 2b")
    }

    @Test func aRenderedMarkdownOrChatViewerKeepsTheSystemBar() {
        let (scrollView, textView) = LeoEditorTextView.make()
        let host = LeoEditorContentHostView(textScrollView: scrollView, textView: textView, showsGutter: false)
        #expect(host.findBar == nil)
        #expect(textView.usesFindBar)
    }
}
