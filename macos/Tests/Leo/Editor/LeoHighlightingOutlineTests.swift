import AppKit
import LeoSyntax
import Testing

@testable import Ghostty
@testable import LeoKit

/// The symbols a buffer lists while its grammar is still compiling, and for a file too big to parse.
@MainActor
struct LeoHighlightingOutlineTests {
    private func hosted() -> (NSWindow, LeoEditorTextView) {
        let (scrollView, textView) = LeoEditorTextView.make()
        let size = NSSize(width: 600, height: 400)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        scrollView.frame = NSRect(origin: .zero, size: size)
        textView.language = .swift
        textView.fileExtension = "swift"
        return (window, textView)
    }

    @Test func theOutlineWaitsForAGrammarThatIsStillCompiling() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        var ready = false
        var finishCompiling: CheckedContinuation<Void, Never>?
        textView.highlighting.isGrammarReady = { _, _ in ready }
        textView.highlighting.loadGrammar = { _, _ in
            await withCheckedContinuation { finishCompiling = $0 }
            ready = true
        }
        textView.load("struct S {}\nfunc f() {}\n", keepingSelection: false)
        await leoWaitUntil { finishCompiling != nil }
        #expect(textView.highlighting.engine == .regex, "the regex highlighter colours it meanwhile")

        let asked = Task { @MainActor in await textView.highlighting.outline() }
        await Task.yield()
        finishCompiling?.resume()
        let outline = await asked.value

        #expect(outline?.symbols.map(\.name) == ["S", "f"], "not the empty outline of a buffer without a document yet")
    }

    @Test func aFileOverTheSymbolLimitWithAGrammarIsTooLargeNotSymbolless() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        // Never ready: nothing parses the megabyte; the language and length are what is asked.
        textView.highlighting.isGrammarReady = { _, _ in false }
        textView.highlighting.loadGrammar = { _, _ in await withCheckedContinuation { (_: CheckedContinuation<Void, Never>) in } }
        textView.load(String(repeating: "// x\n", count: LeoEditorHighlighting.symbolsLimit / 5 + 10), keepingSelection: false)

        #expect(textView.highlighting.isTooLargeForSymbols)
    }

    @Test func aSmallFileOrOneWithoutAGrammarIsNeverTooLarge() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.highlighting.isGrammarReady = { _, _ in false }
        textView.highlighting.loadGrammar = { _, _ in await withCheckedContinuation { (_: CheckedContinuation<Void, Never>) in } }
        textView.load("let a = 1\n", keepingSelection: false)
        #expect(!textView.highlighting.isTooLargeForSymbols)

        textView.language = .plainText
        textView.load(String(repeating: "x\n", count: LeoEditorHighlighting.symbolsLimit / 2 + 10), keepingSelection: false)
        #expect(!textView.highlighting.isTooLargeForSymbols, "plain text has no symbols to be too large for")
    }
}
