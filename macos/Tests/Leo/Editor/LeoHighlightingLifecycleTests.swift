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

    /// The colour a character is displayed in: what its layout fragment's
    /// paragraph carries (laid out first, so the fragment exists).
    func color(at offset: Int, in textView: LeoEditorTextView) -> NSColor? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager else { return nil }
        layoutManager.ensureLayout(for: layoutManager.documentRange)
        guard let location = content.location(layoutManager.documentRange.location, offsetBy: offset),
              let fragment = layoutManager.textLayoutFragment(for: location),
              let paragraph = fragment.textElement as? NSTextParagraph,
              let start = fragment.textElement?.elementRange?.location else { return nil }
        let inParagraph = content.offset(from: start, to: location)
        guard inParagraph < paragraph.attributedString.length else { return nil }
        return paragraph.attributedString.attribute(.foregroundColor, at: inParagraph, effectiveRange: nil) as? NSColor
    }

    /// An agent rewrites the file: `load` brings the new text, and the
    /// paragraphs it did not touch keep their colour at once, with no pass
    /// in between (a flash of plain text otherwise).
    @Test func aReloadKeepsTheColourOfParagraphsItDidNotChange() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load("let a = 1\nlet b = 2\nlet c = 3\n", keepingSelection: false)
        await textView.highlighting.settled()
        #expect(color(at: 20, in: textView) == textView.theme.color(for: .keyword))

        textView.load("let a = 99\nlet b = 2\nlet c = 3\n", keepingSelection: false)

        #expect(textView.string == "let a = 99\nlet b = 2\nlet c = 3\n")
        // "let c" moved one character; it is still a keyword, before any new pass.
        #expect(color(at: 21, in: textView) == textView.theme.color(for: .keyword))
        #expect(color(at: 11, in: textView) == textView.theme.color(for: .keyword))
    }

    @Test func aChangedEmojiAtTheStartKeepsTheRestColoured() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load("\u{1F600}a b\nlet x = 1\n", keepingSelection: false)
        await textView.highlighting.settled()

        textView.load("\u{1F601}a b\nlet x = 1\n", keepingSelection: false)

        #expect(textView.string == "\u{1F601}a b\nlet x = 1\n")
        #expect(color(at: 6, in: textView) == textView.theme.color(for: .keyword))
    }

    /// Loading is not an edit: nothing becomes undoable and the text view's
    /// delegate hears no change (the dirty flag follows that notification).
    @Test func aReloadIsNeitherUndoableNorADirtyingEdit() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        var changes = 0
        let token = NotificationCenter.default.addObserver(forName: NSText.didChangeNotification, object: textView, queue: nil) { _ in changes += 1 }
        defer { NotificationCenter.default.removeObserver(token) }

        textView.load("let a = 1\nlet b = 2\n", keepingSelection: false)
        textView.load("let a = 9\nlet b = 2\n", keepingSelection: false)

        #expect(!textView.documentUndoManager.canUndo)
        #expect(changes == 0)
    }

    /// Colour is kept for the painted window only: scrolling through a big
    /// file must not pile spans up (every edit walks them all).
    @Test func scrollingDoesNotPileUpSpans() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        let scrollView = try #require(textView.enclosingScrollView)
        let lines = (0..<20_000).map { "let v\($0) = \($0) // c" }.joined(separator: "\n")
        textView.load(lines, keepingSelection: false)
        await textView.highlighting.settled()
        let firstWindow = try #require(textView.highlighting.paintedRange)

        scrollView.contentView.scroll(to: NSPoint(x: 0, y: textView.frame.height * 0.8))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        scrollView.layoutSubtreeIfNeeded()
        // TextKit 2 moves its viewport on its own turn; wait for the repaint it triggers.
        // ... and the old window's colour has been let go.
        func caughtUp() -> Bool {
            guard let painted = textView.highlighting.paintedRange, painted != firstWindow else { return false }
            return textView.syntaxDecorator.spans.all.allSatisfy { NSIntersectionRange($0.range, painted).length > 0 }
        }
        for _ in 0..<50 where !caughtUp() {
            await Task.yield()
            await textView.highlighting.settled()
        }

        let window2 = try #require(textView.highlighting.paintedRange)
        #expect(window2.location > NSMaxRange(firstWindow))
        let spans = textView.syntaxDecorator.spans.all
        #expect(!spans.isEmpty)
        #expect(spans.allSatisfy { NSIntersectionRange($0.range, window2).length > 0 })
    }

    /// One programmatic jump (find-next, go to line) colours the region it lands
    /// in once the view has laid out: nothing scrolls again after it.
    @Test func aProgrammaticJumpColoursWhereItLands() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        let lines = (0..<20_000).map { "let v\($0) = \($0) // c" }.joined(separator: "\n")
        textView.load(lines, keepingSelection: false)
        await textView.highlighting.settled()
        let target = (lines as NSString).range(of: "let v15000 = ")

        textView.scrollRangeToVisible(target)
        // A normal display pass: layout, then the run loop's own turns; no forced re-check.
        window.displayIfNeeded()
        for _ in 0..<20 where textView.highlighting.paintedRange.map({ NSIntersectionRange($0, target) != target }) ?? true {
            await Task.yield()
            await textView.highlighting.settled()
        }

        #expect(textView.syntaxDecorator.spans.all.contains { NSIntersectionRange($0.range, target).length > 0 && $0.token == .keyword })
    }

    /// A highlight pass must not land in the middle of an input-method
    /// composition (it re-vends the text the marked range lives in); it is
    /// applied when the composition ends.
    @Test func aPassWaitsForCompositionToEnd() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load("let a = 1\n", keepingSelection: false)
        await textView.highlighting.settled()
        #expect(!textView.syntaxDecorator.spans.all.isEmpty)

        textView.setSelectedRange(NSRange(location: 10, length: 0))
        textView.setMarkedText("\u{3042}", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(textView.hasMarkedText())
        // The colours are gone (say an edit dropped them); a pass would restore them.
        textView.syntaxDecorator.removeAll()
        textView.highlightEdits()
        await textView.highlighting.settled()
        #expect(textView.syntaxDecorator.spans.all.isEmpty)

        textView.unmarkText()
        await textView.highlighting.settled()

        #expect(!textView.hasMarkedText())
        #expect(textView.syntaxDecorator.spans.all.contains { $0.token == .keyword })
    }
}
