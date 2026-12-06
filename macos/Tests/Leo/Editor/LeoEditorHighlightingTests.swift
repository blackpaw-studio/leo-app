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

    /// The colour a character is drawn in: its rendering attribute, else the
    /// plain text colour.
    private func color(at offset: Int, in textView: LeoEditorTextView) -> NSColor? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let location = content.location(layoutManager.documentRange.location, offsetBy: offset) else { return nil }
        var colour: NSColor?
        layoutManager.enumerateRenderingAttributes(from: location, reverse: false) { _, attributes, _ in
            colour = attributes[.foregroundColor] as? NSColor
            return false
        }
        return colour
    }

    /// Rendering attributes change nothing on screen by themselves: text already
    /// drawn (a late tree-sitter result, the regex fallback) stays plain until
    /// the view draws again, and in the live window a dirty flag alone did not
    /// get it drawn. Committing leaves nothing pending.
    @Test func committingColoursDrawsTheViewNow() {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load(Self.source, keepingSelection: false)
        window.orderFrontRegardless()
        textView.displayIfNeeded()

        let sink = textView.highlightSink
        sink.paint(NSRange(location: 0, length: 3), token: .keyword)
        sink.commit(NSRange(location: 0, length: 3))

        #expect(!textView.needsDisplay)
    }

    /// What the view draws, not what the layout manager holds: text that was
    /// already drawn changes colour when painted afterwards.
    @Test func paintingAfterFirstDrawChangesThePixels() throws {
        let (window, textView) = hosted()
        defer { window.close() }
        textView.load(Self.source, keepingSelection: false)
        textView.layoutSubtreeIfNeeded()
        let before = try pixels(of: textView)

        let sink = textView.highlightSink
        let whole = NSRange(location: 0, length: textView.textLength)
        sink.paint(whole, token: .keyword)
        sink.commit(whole)
        let after = try pixels(of: textView)

        #expect(before != after)
    }

    private func pixels(of view: NSView) throws -> Data {
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        return try #require(rep.representation(using: .tiff, properties: [:]))
    }

    @Test func swiftKeywordGetsKeywordColorAsRenderingAttribute() async throws {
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
        textView.highlighting.makeDocument = { _, _, _, _ in nil }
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
        #expect(color(at: 0, in: textView) == nil)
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
