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
}
