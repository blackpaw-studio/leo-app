import AppKit
import LeoSyntax
import Testing

@testable import Ghostty
@testable import LeoKit

/// One buffer, many views (engine spec, decision 13): one `NSTextStorage`
/// and undo manager per document, a content storage and layout manager per
/// view, fed by the buffer's fan-out. The checks the shared-buffer spike
/// ran by hand, kept as tests.
@MainActor
struct LeoEditorSharedBufferTests {
    private static let size = NSSize(width: 600, height: 400)
    private static let swiftSource = "let a = 1\nlet b = 2\n"
    /// Run-loop passes for AppKit's deferred work after an edit to run
    /// (TextKit offers no hook to wait on); each pass handles what is due.
    private static let settlingPasses = 5

    /// A view of `buffer` in a window of its own, laid out.
    private final class HostedView {
        let window: NSWindow
        let scrollView: NSScrollView
        let textView: LeoEditorTextView

        init(_ views: (NSScrollView, LeoEditorTextView)) {
            (scrollView, textView) = views
            window = NSWindow(contentRect: NSRect(origin: .zero, size: LeoEditorSharedBufferTests.size), styleMask: [.titled], backing: .buffered, defer: false)
            // ARC owns it: the default would release it again on close.
            window.isReleasedWhenClosed = false
            window.contentView = scrollView
            scrollView.frame = NSRect(origin: .zero, size: LeoEditorSharedBufferTests.size)
            scrollView.layoutSubtreeIfNeeded()
            layOut()
        }

        var stack: LeoEditorViewStack { textView.viewStack! }

        func layOut() {
            textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        }

        /// The text of the first laid-out fragment, as this view displays it.
        var firstFragmentText: String? {
            guard let layoutManager = textView.textLayoutManager else { return nil }
            var text: String?
            layoutManager.enumerateTextLayoutFragments(from: layoutManager.documentRange.location, options: [.ensuresLayout]) { fragment in
                text = (fragment.textElement as? NSTextParagraph)?.attributedString.string
                return false
            }
            return text
        }

        /// The colour this view displays at `offset`.
        func color(at offset: Int) -> NSColor? {
            guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
                  let location = content.location(layoutManager.documentRange.location, offsetBy: offset) else { return nil }
            layoutManager.ensureLayout(for: NSTextRange(location: location))
            guard let fragment = layoutManager.textLayoutFragment(for: location),
                  let paragraph = fragment.textElement as? NSTextParagraph,
                  let start = fragment.textElement?.elementRange?.location else { return nil }
            let inParagraph = content.offset(from: start, to: location)
            guard inParagraph < paragraph.attributedString.length else { return nil }
            return paragraph.attributedString.attribute(.foregroundColor, at: inParagraph, effectiveRange: nil) as? NSColor
        }

        func close() {
            window.contentView = nil
            window.close()
        }
    }

    private func endOfText(_ view: HostedView) {
        view.textView.setSelectedRange(NSRange(location: view.textView.textLength, length: 0))
    }

    private func type(_ text: String, in view: HostedView) {
        view.textView.insertText(text, replacementRange: view.textView.selectedRange())
    }

    // MARK: - Through the panes

    /// Two tabs on one row's store show one document: what one types the
    /// other shows, and one undo (from the other tab) serves both.
    @Test
    func typingInOneTabShowsInTheOtherAndOneUndoServesBoth() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let models = (0..<2).map { _ in LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store) }
            let panes = models.map { LeoEditorPaneViewController(model: $0) }
            let windows = panes.map { pane in
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = pane.view
                return window
            }
            defer { windows.forEach { $0.contentView = nil; $0.close() } }
            let fileID = LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "one\ntwo\n"))
            for model in models { try await model.open(fileID) }
            let (a, b) = (panes[0], panes[1])
            // Each pane shows its model's document a main-queue turn after it's published.
            await mainQueueTurn()
            #expect(a.textView.string == "one\ntwo\n" && b.textView.string == "one\ntwo\n")

            a.textView.setSelectedRange(NSRange(location: 0, length: 0))
            a.textView.insertText("typed ", replacementRange: a.textView.selectedRange())

            #expect(b.textView.string == "typed one\ntwo\n")
            #expect(models[0].document?.isDirty == true)
            #expect(b.textView.undoManager === a.textView.undoManager)

            b.textView.undo(nil)

            #expect(a.textView.string == "one\ntwo\n")
            #expect(b.textView.string == "one\ntwo\n")
            #expect(models[1].document?.isDirty == false)
            for model in models { await model.release() }
        }
    }

    /// A reload with new contents replaces the buffer once: each view gets
    /// one character edit, and undo forgets what came before.
    @Test
    func aReloadReplacesTheTextOnce() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let path = try sandbox.file("a.txt", "one\ntwo\n")
            let document = try await LeoEditorDocument.open(LeoEditorFileID(host: .local, path: path), access: LeoFileAccessor.local(), policy: .default)
            let a = HostedView(document.buffer.makeViewStack())
            let b = HostedView(document.buffer.makeViewStack())
            defer { a.close(); b.close() }
            endOfText(a)
            type("three\n", in: a)
            document.buffer.undoManager.removeAllActions()
            _ = await document.save()
            let editsBefore = (a.stack.characterEdits, b.stack.characterEdits)

            _ = try sandbox.file("a.txt", "one\nTWO\nthree\n")
            await document.reload()

            #expect(a.textView.string == "one\nTWO\nthree\n")
            #expect(b.textView.string == "one\nTWO\nthree\n")
            #expect(a.stack.characterEdits == editsBefore.0 + 1)
            #expect(b.stack.characterEdits == editsBefore.1 + 1)
            #expect(!document.buffer.undoManager.canUndo)
            #expect(!document.isDirty)
            await document.close()
        }
    }

    /// An edit made to the storage directly (a reload, Replace) moves each
    /// view's caret once, and it stays there: without every view's editing
    /// transaction around it, a view shifts its caret again a turn later.
    @Test
    func anEditFromOutsideMovesEachCaretOnce() {
        let buffer = LeoEditorBuffer(text: "alpha\nbeta\n")
        let a = HostedView(buffer.makeViewStack())
        let b = HostedView(buffer.makeViewStack())
        defer { a.close(); b.close() }
        a.textView.setSelectedRange(NSRange(location: 6, length: 0))
        b.textView.setSelectedRange(NSRange(location: 6, length: 0))

        buffer.setText("XXalpha\nbeta\n")
        // The late adjustment lands on a later pass of the run loop.
        for _ in 0..<Self.settlingPasses { RunLoop.current.run(mode: .default, before: .distantPast) }

        #expect(a.textView.selectedRange() == NSRange(location: 8, length: 0))
        #expect(b.textView.selectedRange() == NSRange(location: 8, length: 0))
    }

    // MARK: - Spike checks

    /// Spike check 1: every edit reaches every view once, and each view's
    /// content storage matches the storage.
    @Test
    func anEditInEitherViewReachesBothOnce() {
        let buffer = LeoEditorBuffer(text: "alpha\nbeta\n")
        let a = HostedView(buffer.makeViewStack())
        let b = HostedView(buffer.makeViewStack())
        defer { a.close(); b.close() }

        a.textView.setSelectedRange(NSRange(location: 0, length: 0))
        type("A", in: a)
        b.textView.setSelectedRange(NSRange(location: 0, length: 0))
        type("B", in: b)
        a.layOut()
        b.layOut()

        for view in [a, b] {
            #expect(view.textView.string == "BAalpha\nbeta\n")
            #expect(view.stack.characterEdits == 2)
            #expect(view.firstFragmentText == "BAalpha\n")
        }
    }

    /// Spike check 2: one undo manager; undo from the view that didn't make
    /// the edit restores the text in both, and the buffer is clean again.
    @Test
    func undoFromTheUnfocusedViewRestoresBoth() {
        let buffer = LeoEditorBuffer(text: "alpha\n")
        buffer.markSaved("alpha\n")
        let a = HostedView(buffer.makeViewStack())
        let b = HostedView(buffer.makeViewStack())
        defer { a.close(); b.close() }
        buffer.undoManager.groupsByEvent = false
        buffer.undoManager.beginUndoGrouping()
        endOfText(a)
        type("XYZ", in: a)
        buffer.undoManager.endUndoGrouping()
        #expect(buffer.isDirty)

        b.textView.undo(nil)

        #expect(a.textView.string == "alpha\n")
        #expect(b.textView.string == "alpha\n")
        #expect(!buffer.isDirty)
        b.textView.redo(nil)
        #expect(a.textView.string == "alpha\nXYZ")
    }

    /// Spike check 1c: a closed view stops receiving edits (its content
    /// storage outlives it), and a view opened later still gets them: the
    /// fan-out keeps the storage's one observer slot.
    @Test
    func closeStopsDeliveryAndAReopenStillReceives() {
        let buffer = LeoEditorBuffer(text: "alpha\n")
        let a = HostedView(buffer.makeViewStack())
        let b = HostedView(buffer.makeViewStack())
        defer { a.close(); b.close() }
        let closed = b.stack

        closed.close()
        closed.close()
        endOfText(a)
        type("!", in: a)

        #expect(closed.characterEdits == 0)
        #expect(buffer.ownsStorageObserver)
        let c = HostedView(buffer.makeViewStack())
        defer { c.close() }
        #expect(buffer.ownsStorageObserver)
        type("?", in: a)
        c.layOut()
        #expect(c.textView.string == "alpha\n!?")
        #expect(c.stack.characterEdits == 1)
        #expect(closed.characterEdits == 0)
    }

    /// Spike check 5: a colour change reaches both views' laid-out text with
    /// no display call: their paragraphs are regenerated.
    @Test
    func colourShowsInBothViewsWithoutADisplayCall() {
        let buffer = LeoEditorBuffer(text: Self.swiftSource)
        let a = HostedView(buffer.makeViewStack())
        let b = HostedView(buffer.makeViewStack())
        defer { a.close(); b.close() }
        let keyword = buffer.theme.color(for: .keyword)
        #expect(a.color(at: 0) != keyword)

        let sink = buffer.highlightSink
        let whole = NSRange(location: 0, length: buffer.textStorage.length)
        sink.reset(whole)
        sink.paint(NSRange(location: 0, length: 3), token: .keyword)
        sink.commit(whole)

        #expect(a.color(at: 0) == keyword)
        #expect(b.color(at: 0) == keyword)
    }

    /// Decision 12: closing one view leaves the other coloured, and it
    /// keeps colouring new edits (the buffer, not a view, drives it).
    @Test
    func closingOneViewLeavesTheOtherHighlighting() async {
        let buffer = LeoEditorBuffer(text: Self.swiftSource, language: .swift, fileExtension: "swift")
        let a = HostedView(buffer.makeViewStack())
        let b = HostedView(buffer.makeViewStack())
        defer { a.close(); b.close() }
        await buffer.highlighting.settled()
        #expect(a.color(at: 0) == buffer.theme.color(for: .keyword))

        b.stack.close()
        endOfText(a)
        type("let c = 3\n", in: a)
        a.textView.highlightEdits()
        await buffer.highlighting.settled()

        let start = (Self.swiftSource as NSString).length
        #expect(a.color(at: 0) == buffer.theme.color(for: .keyword))
        #expect(a.color(at: start) == buffer.theme.color(for: .keyword))
    }

    /// Spike Gotcha 6: an external edit (a reload) waits while any view is
    /// composing, then applies when the composition ends.
    @Test
    func aReloadDuringMarkedTextWaitsForTheComposition() {
        let buffer = LeoEditorBuffer(text: "alpha\n")
        let a = HostedView(buffer.makeViewStack())
        let b = HostedView(buffer.makeViewStack())
        defer { a.close(); b.close() }
        endOfText(a)
        a.textView.setMarkedText("\u{3042}", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(buffer.hasMarkedText)

        buffer.applyExternalText("reloaded\n")

        #expect(a.textView.hasMarkedText())
        #expect(buffer.text == "alpha\n\u{3042}")
        #expect(b.textView.string == "alpha\n\u{3042}")

        a.textView.unmarkText()

        #expect(buffer.text == "reloaded\n")
        #expect(b.textView.string == "reloaded\n")
    }

    /// Review P2: a reload waiting out a composition hasn't landed, so the
    /// buffer is still based on the old version: Save then conflicts with
    /// the new file on disk instead of writing the old text over it.
    @Test
    func aSaveWhileAReloadWaitsForACompositionDoesNotOverwriteTheDisk() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let path = try sandbox.file("a.txt", "one\n")
            let document = try await LeoEditorDocument.open(LeoEditorFileID(host: .local, path: path), access: LeoFileAccessor.local(), policy: .default)
            let a = HostedView(document.buffer.makeViewStack())
            defer { a.close() }
            endOfText(a)
            a.textView.setMarkedText("\u{3042}", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            _ = try sandbox.file("a.txt", "the new version on disk\n")
            await document.reload()
            #expect(document.buffer.text == "one\n\u{3042}", "the reload waits")

            let outcome = await document.save()

            #expect(outcome != .saved)
            #expect(try sandbox.contents("a.txt") == "the new version on disk\n")
            a.textView.unmarkText()
            #expect(document.buffer.text == "the new version on disk\n")
            await document.close()
        }
    }

    /// The document and its buffer are freed once the last view closes and
    /// the store lets go: nothing (fan-out, view stack, highlighter) keeps
    /// them alive.
    @Test
    func theDocumentAndBufferAreFreedAfterTheLastReleaseAndViewsClose() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            weak var weakDocument: LeoEditorDocument?
            weak var weakBuffer: LeoEditorBuffer?
            let store = LeoEditorDocumentStore()
            let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "one\n")))
            weakDocument = model.document
            weakBuffer = model.document?.buffer
            // AppKit may keep a text view alive past its window (a plain TK2
            // NSTextView outlives an autorelease pool here), so the views are
            // held on purpose: closing the document must let go of them.
            let (bare, hosted) = try openViews(on: #require(weakBuffer))

            await model.release()
            await mainQueueTurn()

            #expect(store.documents.isEmpty)
            #expect(weakDocument == nil)
            #expect(weakBuffer == nil)
            withExtendedLifetime((bare, hosted)) {}
        }
    }

    /// One bare view that typed and one hosted view that typed and closed
    /// its window, without keeping the buffer in a local.
    private func openViews(on buffer: LeoEditorBuffer) -> (LeoEditorTextView, HostedView) {
        let (_, bare) = buffer.makeViewStack()
        bare.insertText("two\n", replacementRange: NSRange(location: 4, length: 0))
        let hosted = HostedView(buffer.makeViewStack())
        endOfText(hosted)
        type("three\n", in: hosted)
        hosted.close()
        return (bare, hosted)
    }

    // MARK: - Performance guard (spike Gotcha 1)

    /// Paragraphs regenerated per view by one keystroke, with two views open
    /// on a buffer of `length` UTF-16 units.
    private func paragraphsRegenerated(length: Int) -> (a: Int, b: Int, edits: (Int, Int)) {
        let line = "a line of filler text for the shared buffer guard\n"
        let text = String(repeating: line, count: length / (line as NSString).length)
        let buffer = LeoEditorBuffer(text: text)
        let a = HostedView(buffer.makeViewStack())
        let b = HostedView(buffer.makeViewStack())
        defer { a.close(); b.close() }
        let decorations = (a.stack.decorations, b.stack.decorations)
        decorations.0.resetVendedParagraphs()
        decorations.1.resetVendedParagraphs()

        a.textView.setSelectedRange(NSRange(location: 0, length: 0))
        type("x", in: a)
        a.layOut()
        b.layOut()

        return (decorations.0.vendedParagraphs, decorations.1.vendedParagraphs, (a.stack.characterEdits, b.stack.characterEdits))
    }

    /// A keystroke regenerates about a screenful of paragraphs in each view,
    /// however long the document: no view walks its whole text.
    @Test
    func aKeystrokeRegeneratesABoundedNumberOfParagraphsPerView() {
        let small = paragraphsRegenerated(length: 64_000)
        let large = paragraphsRegenerated(length: 1_000_000)

        // A 400 pt window shows ~30 lines; TextKit 2 lays out about a screen
        // beyond it. 1 MB here is ~20,000 lines, so a walk would be obvious.
        let screenfuls = 150
        // Non-vacuous: the keystroke's own paragraph is regenerated in both.
        #expect(large.a > 0 && large.b > 0)
        for count in [large.a, large.b, small.a, small.b] { #expect(count <= screenfuls) }
        // Independent of size: the large buffer costs what the small one does.
        let slack = 8
        #expect(large.a <= small.a + slack)
        #expect(large.b <= small.b + slack)
        #expect(large.edits.0 == 1, "one forwarded edit per view")
        #expect(large.edits.1 == 1, "one forwarded edit per view")
    }
}

/// Returns once the main queue has run everything queued before the call
/// (what `receive(on: DispatchQueue.main)` delivers).
@MainActor
private func mainQueueTurn() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
    }
}
