import AppKit
import LeoSyntax
import Testing

@testable import Ghostty
@testable import LeoKit

/// How the highlighter behaves around a reload, a long line, a slow query
/// and a grammar that is not loaded yet.
@MainActor
struct LeoHighlightingLifecycleTests {
    static let source = "let x = 1 // note\nstruct S {}\n"

    func hosted() -> (NSWindow, LeoEditorTextView) {
        let (scrollView, textView) = LeoEditorTextView.make()
        let size = NSSize(width: 600, height: 400)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        // ARC owns it: the default would release it again on close.
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        scrollView.frame = NSRect(origin: .zero, size: size)
        scrollView.layoutSubtreeIfNeeded()
        textView.language = .swift
        textView.fileExtension = "swift"
        return (window, textView)
    }

    /// A reload that finds the same text keeps the colours until the first
    /// pass over it lands: no flash of plain text.
    @Test func aTreeSitterReloadKeepsTheColoursUntilTheFirstPaint() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load(Self.source, keepingSelection: false)
        await textView.highlighting.settled()
        #expect(!textView.syntaxDecorator.spans.all.isEmpty)

        textView.highlighting.reload(language: .swift, fileExtension: "swift")

        #expect(!textView.syntaxDecorator.spans.all.isEmpty)
        await textView.highlighting.settled()
        #expect(!textView.syntaxDecorator.spans.all.isEmpty)
    }

    /// A line over the long-line limit stays plain for tree-sitter too, as
    /// it does for the regex highlighter; the short lines around it don't.
    @Test func aVeryLongLineStaysPlain() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        let long = "let s = \"" + String(repeating: "a", count: LeoSyntaxHighlighter.longLineLimit * 4) + "\""
        textView.load(long + "\nlet y = 1\n", keepingSelection: false)
        await textView.highlighting.settled()

        #expect(textView.highlighting.engine == .treeSitter)
        let spans = textView.syntaxDecorator.spans.all
        let longLength = (long as NSString).length
        #expect(!spans.contains { NSIntersectionRange($0.range, NSRange(location: 0, length: longLength)).length > 0 })
        #expect(spans.contains { $0.range.location > longLength && $0.token == .keyword })
    }

    @Test func aMegabyteOnOneLineStaysPlain() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load("let s = \"" + String(repeating: "a", count: 1_000_000) + "\"", keepingSelection: false)
        await textView.highlighting.settled()

        #expect(textView.syntaxDecorator.spans.all.isEmpty)
    }

    /// A query that never answers (Neon does not check for cancellation)
    /// must still hit the budget, hand over to the regex highlighter and
    /// leave nothing in flight.
    @Test func aQueryThatNeverAnswersFallsBackToRegex() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        var logged: [String] = []
        var parked: CheckedContinuation<[LeoTreeSitterDocument.Highlight], Error>?
        defer { parked?.resume(throwing: CancellationError()) }
        textView.highlighting.log = { logged.append($0) }
        // The clock: the budget has always already run out.
        textView.highlighting.sleep = { _ in }
        // The parse is never current, so the query has to be waited for.
        textView.highlighting.readyHighlights = { _, _ in nil }
        textView.highlighting.waitForHighlights = { _, _ in
            try await withCheckedThrowingContinuation { parked = $0 }
        }

        textView.load(Self.source, keepingSelection: false)
        await textView.highlighting.settled()

        #expect(textView.highlighting.engine == .regex)
        #expect(logged.count == 1)
        #expect(logged.first?.contains("timedOut") == true)
        #expect(textView.syntaxDecorator.spans.all.contains { $0.token == .keyword })
    }

    /// Compiling a grammar takes about a second the first time: the text is
    /// coloured by the regex highlighter meanwhile and tree-sitter takes over
    /// when the grammar is ready, without the open waiting for it.
    @Test func aGrammarThatIsNotLoadedYetWaitsOffTheOpen() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        var ready = false
        textView.highlighting.isGrammarReady = { _, _ in ready }
        textView.highlighting.loadGrammar = { _, _ in ready = true }

        textView.load(Self.source, keepingSelection: false)

        #expect(textView.highlighting.engine == .regex)
        #expect(textView.syntaxDecorator.spans.all.contains { $0.token == .keyword })

        await textView.highlighting.settled()

        #expect(textView.highlighting.engine == .treeSitter)
        #expect(textView.syntaxDecorator.spans.all.contains { $0.token == .keyword })
    }
}
