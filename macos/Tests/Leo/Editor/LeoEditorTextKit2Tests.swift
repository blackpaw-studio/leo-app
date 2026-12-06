import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The editor runs on TextKit 2 (the engine spec requires a non-nil
/// `textLayoutManager`): touching `layoutManager` anywhere silently drops a
/// view to TextKit 1, so these watch the stack through every operation.
@MainActor
struct LeoEditorTextKit2Tests {
    private static let swiftSource = "import Foundation\n\nstruct Point {\n    let x = 1 // one\n}\n"

    /// A view sized in a window, so layout (and reveal's scrolling) is real.
    private func hosted(
        contentStorage: NSTextContentStorage? = nil, size: NSSize = NSSize(width: 600, height: 400)
    ) -> (NSWindow, NSScrollView, LeoEditorTextView) {
        let (scrollView, textView) = LeoEditorTextView.make(contentStorage: contentStorage)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        // ARC owns it: the default would release it again on close.
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        scrollView.frame = NSRect(origin: .zero, size: size)
        scrollView.layoutSubtreeIfNeeded()
        return (window, scrollView, textView)
    }

    @Test func textLayoutManagerSurvivesLoadEditRevertRevealHighlight() {
        let (window, _, textView) = hosted()
        defer { window.close() }
        textView.language = .swift
        #expect(textView.isTextKit2)

        textView.load(Self.swiftSource, keepingSelection: false)
        #expect(textView.isTextKit2)

        textView.setSelectedRange(NSRange(location: 0, length: 6))
        textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(textView.isTextKit2)

        textView.revertEdit(to: Self.swiftSource)
        #expect(textView.isTextKit2)
        #expect(textView.string == Self.swiftSource)

        textView.reveal(line: 4, column: 5)
        #expect(textView.isTextKit2)

        textView.highlightEdits()
        textView.assertTextKit2()
        #expect(textView.isTextKit2)
    }

    @Test func aProvidedContentStorageIsTheOneTheViewUses() {
        let shared = NSTextContentStorage()
        let (window, _, textView) = hosted(contentStorage: shared)
        defer { window.close() }
        textView.load("shared", keepingSelection: false)
        #expect(textView.textContentStorage === shared)
        #expect(shared.textStorage?.string == "shared")
    }

    /// Highlighting is not an edit: after a load nothing is undoable, and a
    /// keystroke followed by one undo restores the text exactly.
    @Test func highlightingNeverEntersUndo() {
        let (window, _, textView) = hosted()
        defer { window.close() }
        textView.language = .swift
        textView.load(Self.swiftSource, keepingSelection: false)
        #expect(!textView.documentUndoManager.canUndo)

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.insertText("// ", replacementRange: NSRange(location: NSNotFound, length: 0))
        textView.highlightEdits()
        #expect(textView.documentUndoManager.canUndo)

        textView.undo(nil)
        #expect(textView.string == Self.swiftSource)
        #expect(!textView.documentUndoManager.canUndo)
    }

    /// The laid-out frame of the line holding the caret, in view coordinates.
    private func caretLineFrame(in textView: LeoEditorTextView) -> NSRect? {
        textView.layoutFrame(of: NSRange(location: textView.selectedRange().location, length: 0))
    }

    /// TextKit 2 estimates the height of text it has not laid out; a reveal
    /// far down a big file must lay out its target first, or it lands short.
    /// Laying it out shifts the estimates over the next run-loop turns, so the
    /// reveal is judged once those have settled (yielding lets them run).
    @Test func revealFarLineInLargeTextLandsOnIt() async throws {
        let (window, scrollView, textView) = hosted()
        defer { window.close() }
        let lines = 100_000
        textView.load((1...lines).map { "line \($0)" }.joined(separator: "\n"), keepingSelection: false)

        textView.reveal(line: lines, column: nil)
        for _ in 0..<1000 {
            if let frame = caretLineFrame(in: textView), scrollView.documentVisibleRect.intersects(frame) { break }
            await Task.yield()
        }

        let frame = try #require(caretLineFrame(in: textView))
        #expect(scrollView.documentVisibleRect.intersects(frame))
        #expect(textView.selectedRange().location == (textView.string as NSString).length - "line \(lines)".count)
    }
}
