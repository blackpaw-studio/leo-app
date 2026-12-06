import AppKit
import LeoSyntax
import Testing

@testable import Ghostty
@testable import LeoKit

/// Which highlighter colours the text, and that its colours are rendering
/// attributes (presentation), never storage attributes (content).
@MainActor
struct LeoEditorHighlightingTests {
    private static let source = "let x = 1 // note\nstruct S {}\n"

    private func hosted() -> (NSWindow, LeoEditorTextView) {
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

    /// The colour a character is displayed in: what the layout fragment's
    /// paragraph carries, which is what the text view draws (laid out first,
    /// so the fragment exists).
    private func color(at offset: Int, in textView: LeoEditorTextView) -> NSColor? {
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

    /// A pass the sink commits is what the next paragraph TextKit lays out
    /// carries: the colour is a display attribute, not something the layout
    /// manager has to be told to redraw.
    @Test func aCommittedPassIsWhatTheFragmentDisplays() throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.language = .plainText
        textView.load(Self.source, keepingSelection: false)
        #expect(color(at: 0, in: textView) != textView.theme.color(for: .keyword))

        let sink = textView.highlightSink
        let whole = NSRange(location: 0, length: textView.textLength)
        sink.reset(whole)
        sink.paint(NSRange(location: 0, length: 3), token: .keyword)
        sink.paint(NSRange(location: 10, length: 7), token: .comment)
        sink.commit(whole)

        #expect(color(at: 0, in: textView) == textView.theme.color(for: .keyword))
        #expect(color(at: 2, in: textView) == textView.theme.color(for: .keyword))
        #expect(color(at: 3, in: textView) != textView.theme.color(for: .keyword))
        #expect(color(at: 12, in: textView) == textView.theme.color(for: .comment))
    }

    /// Re-colouring a paragraph that was already laid out replaces it.
    @Test func recolouringAnAlreadyLaidOutParagraphChangesIt() throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.language = .plainText
        textView.load(Self.source, keepingSelection: false)
        let sink = textView.highlightSink
        let whole = NSRange(location: 0, length: textView.textLength)
        sink.reset(whole)
        sink.paint(NSRange(location: 0, length: 3), token: .keyword)
        sink.commit(whole)
        #expect(color(at: 0, in: textView) == textView.theme.color(for: .keyword))

        sink.reset(whole)
        sink.paint(NSRange(location: 0, length: 3), token: .string)
        sink.commit(whole)

        #expect(color(at: 0, in: textView) == textView.theme.color(for: .string))
    }

    @Test func swiftKeywordGetsKeywordColour() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load(Self.source, keepingSelection: false)
        await textView.highlighting.settled()

        #expect(textView.highlighting.engine == .treeSitter)
        #expect(color(at: 0, in: textView) == textView.theme.color(for: .keyword))
        #expect(color(at: 4, in: textView) != textView.theme.color(for: .keyword))
        #expect(color(at: 10, in: textView) == textView.theme.color(for: .comment))
    }

    @Test func typingReHighlightsIncrementally() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load("x = 1\n", keepingSelection: false)
        await textView.highlighting.settled()
        #expect(color(at: 0, in: textView) != textView.theme.color(for: .keyword))

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.insertText("let ", replacementRange: NSRange(location: NSNotFound, length: 0))
        textView.highlightEdits()
        await textView.highlighting.settled()

        #expect(textView.string == "let x = 1\n")
        #expect(color(at: 0, in: textView) == textView.theme.color(for: .keyword))
        // The old position of the digit moved with the edit; the number is still a number.
        #expect(color(at: 8, in: textView) == textView.theme.color(for: .number))
    }

    @Test func failingGrammarFallsBackToRegexAndLogsOnce() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        var logged: [String] = []
        textView.highlighting.makeDocument = { _, _, _, _, _ in nil }
        textView.highlighting.log = { logged.append($0) }

        textView.load(Self.source, keepingSelection: false)
        await textView.highlighting.settled()

        #expect(textView.highlighting.engine == .regex)
        #expect(color(at: 0, in: textView) == textView.theme.color(for: .keyword))
        #expect(logged.count == 1)
    }

    @Test func aFailedQueryFallsBackOnceAndLogsOnce() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        var logged: [String] = []
        textView.highlighting.log = { logged.append($0) }
        textView.load(Self.source, keepingSelection: false)
        // The first load of a grammar compiles it off the main thread and reloads after;
        // wait for that, so this doesn't depend on an earlier test having warmed it.
        await textView.highlighting.settled()
        #expect(textView.highlighting.engine == .treeSitter)

        textView.highlighting.fallBackToRegex(because: "query failed")
        textView.highlighting.fallBackToRegex(because: "query failed again")
        await textView.highlighting.settled()

        #expect(textView.highlighting.engine == .regex)
        #expect(logged.count == 1)
        #expect(color(at: 0, in: textView) == textView.theme.color(for: .keyword))
    }

    @Test func overFiveMegabytesStaysPlain() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        let line = "let x = 1\n"
        textView.load(String(repeating: line, count: LeoEditorHighlighting.treeSitterLimit / line.utf8.count + 1), keepingSelection: false)
        await textView.highlighting.settled()

        #expect(textView.highlighting.engine == .plain)
        #expect(color(at: 0, in: textView) != textView.theme.color(for: .keyword))
    }

    @Test func storageCarriesNoColourAttributes() async throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load(Self.source, keepingSelection: false)
        await textView.highlighting.settled()
        let storage = try #require(textView.textStorage)

        var colours: [NSColor] = []
        storage.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            if let colour = value as? NSColor { colours.append(colour) }
        }
        #expect(Set(colours).isSubset(of: [textView.theme.plainColor]))
        #expect(color(at: 0, in: textView) == textView.theme.color(for: .keyword))
    }
}
