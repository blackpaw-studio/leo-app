import AppKit

/// The editor's text view: plain monospaced text with the built-in
/// highlighter, and its own undo stack (the window's undo manager is the
/// app's, which undoes closing tabs, not typing).
final class LeoEditorTextView: LeoFindableTextView {
    /// Highlight the whole document on every edit up to this size (UTF-16
    /// units); beyond it, only the edited lines (a construct opened above
    /// them, like a block comment, may then be coloured stale).
    static let fullHighlightLimit = 256_000
    /// Beyond this, no highlighting at all (a read-only 20 MB log shows as
    /// plain text rather than stalling on the regex pass).
    static let highlightLimit = 2_000_000
    /// Rounds of lay out and scroll a reveal makes before giving up.
    private static let maxRevealRounds = 6

    var language = LeoEditorLanguage.plainText
    let theme = LeoSyntaxTheme.system()
    /// Set per document, so switching files never undoes into another file.
    var documentUndoManager = UndoManager()
    /// Where edits landed since the last highlight pass.
    private var pendingHighlight: NSRange?
    /// The selection when the pending user edit began.
    private var selectionBeforeEdit: NSRange?
    /// Shared by the highlighters: a storage has one delegate.
    private(set) var editObserver: LeoTextEditObserver?
    private var cancelEditTracking: (() -> Void)?

    /// Builds the TextKit 2 stack explicitly (content storage, layout
    /// manager, container, then the view) so a shared buffer can supply its
    /// own `contentStorage`; `textLayoutManager` is never nil.
    static func make(contentStorage: NSTextContentStorage? = nil) -> (NSScrollView, LeoEditorTextView) {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let storage = contentStorage ?? NSTextContentStorage()
        if storage.textStorage == nil { storage.textStorage = NSTextStorage() }
        let layoutManager = NSTextLayoutManager()
        storage.addTextLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.textContainer = container

        let textView = LeoEditorTextView(frame: NSRect(origin: .zero, size: scrollView.contentSize), textContainer: container)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.configure()
        scrollView.documentView = textView
        return (scrollView, textView)
    }

    private func configure() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        textContainerInset = NSSize(width: 6, height: 8)
        font = theme.font
        textColor = theme.plainColor
        backgroundColor = .textBackgroundColor
        typingAttributes = [.font: theme.font, .foregroundColor: theme.plainColor]
        let observer = LeoTextEditObserver { [weak self] in self?.textContentStorage?.textStorage }
        editObserver = observer
        cancelEditTracking = observer.observe { [weak self] edit in
            guard let self else { return }
            pendingHighlight = pendingHighlight.map { NSUnionRange($0, edit.range) } ?? edit.range
        }
        setAccessibilityLabel("Editor")
    }

    deinit { cancelEditTracking?() }

    /// Whether the view still runs on TextKit 2. Anything that touches
    /// `layoutManager` silently drops a view to TextKit 1, so this reads
    /// only the TextKit 2 objects.
    var isTextKit2: Bool { textLayoutManager != nil && textContentStorage != nil }

    /// Debug-build check, called after load, edit, revert, reveal, highlight
    /// and find.
    func assertTextKit2() {
        assert(isTextKit2, "LeoEditorTextView fell back to TextKit 1")
    }

    /// The rendering-attribute sink highlighters write through.
    var highlightSink: LeoRenderingAttributeSink {
        LeoRenderingAttributeSink(layoutManager: textLayoutManager, theme: theme)
    }

    /// Replaces the whole text (a newly opened or reloaded file), keeping
    /// a caret where the selection began, if it still fits: the new text
    /// may be unrelated, so a selection over it would be meaningless.
    func load(_ text: String, keepingSelection: Bool) {
        let location = keepingSelection ? selectedRange().location : 0
        load(text, selecting: NSRange(location: location, length: 0))
        if !keepingSelection { scrollToBeginningOfDocument(nil) }
    }

    /// Undoes a refused user edit: back to `text`, with the selection the
    /// edit replaced (typing collapses it to a caret).
    func revertEdit(to text: String) {
        let selection = selectionBeforeEdit ?? selectedRange()
        selectionBeforeEdit = nil
        load(text, selecting: selection)
    }

    /// Sets `text` and selects `selection`, clamped to it and widened to
    /// whole composed characters (never half a surrogate pair).
    private func load(_ text: String, selecting selection: NSRange) {
        string = text
        highlightAll()
        pendingHighlight = nil
        let nsText = text as NSString
        let location = min(selection.location, nsText.length)
        let clamped = NSRange(location: location, length: min(selection.length, nsText.length - location))
        let snapped = clamped.length > 0
            ? nsText.rangeOfComposedCharacterSequences(for: clamped)
            : NSRange(location: location < nsText.length ? nsText.rangeOfComposedCharacterSequence(at: location).location : location, length: 0)
        setSelectedRange(snapped)
        assertTextKit2()
    }

    /// Records the selection before the first step of a user edit (a
    /// compound one, like a smart substitution, asks more than once). A
    /// vetoed first step never reaches `didChangeText`, so it drops its
    /// own record.
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        let isFirstStep = selectionBeforeEdit == nil
        if isFirstStep { selectionBeforeEdit = selectedRange() }
        let allowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        if !allowed, isFirstStep { selectionBeforeEdit = nil }
        return allowed
    }

    /// The edit has landed (and `textDidChange` has run): forget it.
    override func didChangeText() {
        super.didChangeText()
        selectionBeforeEdit = nil
        assertTextKit2()
    }

    /// Where `reveal` puts the caret, and the line it's on.
    struct Caret: Equatable {
        let location: Int
        let line: NSRange
    }

    /// Puts the caret on `line` (and `column`), 1-based, and scrolls to it.
    func reveal(line: Int, column: Int?) {
        let caret = Self.caret(line: line, column: column, in: string as NSString)
        setSelectedRange(NSRange(location: caret.location, length: 0))
        scrollToVisibleAfterLayout(caret.line)
        showFindIndicator(for: caret.line.length > 0 ? caret.line : NSRange(location: caret.location, length: 0))
        assertTextKit2()
    }

    /// The caret for `line` and `column` (1-based) in `text`: past the
    /// last line, on it; past the end of its line, at the end. Any `Int`
    /// is safe.
    static func caret(line: Int, column: Int?, in text: NSString) -> Caret {
        var location = 0
        var current = 1
        while current < line, location < text.length {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(paragraph)
            current += 1
        }
        let lineRange = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        var lineEnd = NSMaxRange(lineRange)
        while lineEnd > lineRange.location, let scalar = UnicodeScalar(text.character(at: lineEnd - 1)),
              CharacterSet.newlines.contains(scalar) {
            lineEnd -= 1
        }
        // Clamped before adding: `column` comes from terminal output.
        let offset = min(max(column ?? 1, 1) - 1, text.length)
        return Caret(location: min(location + offset, lineEnd), line: lineRange)
    }

    /// Scrolls to `range`. TextKit 2 estimates the height of text it hasn't
    /// laid out, so a far target is laid out first and its real frame
    /// scrolled to. Laying it out shifts the estimates (the target drifts
    /// off screen), so the check repeats on the next run-loop turns, a few
    /// rounds at most.
    private func scrollToVisibleAfterLayout(_ range: NSRange, rounds: Int = LeoEditorTextView.maxRevealRounds) {
        guard rounds > 0 else { return }
        guard let frame = layoutFrame(of: range) else { return scrollRangeToVisible(range) }
        // A newer reveal, or the user moving the caret, supersedes this one.
        guard NSLocationInRange(selectedRange().location, NSRange(location: range.location, length: range.length + 1)) else { return }
        if visibleRect.intersects(frame) { return }
        scrollToVisible(frame.insetBy(dx: 0, dy: -frame.height * 2))
        DispatchQueue.main.async { [weak self] in self?.scrollToVisibleAfterLayout(range, rounds: rounds - 1) }
    }

    /// The frame, in view coordinates, of the layout fragment holding the
    /// start of `range`, laid out first so it is exact.
    func layoutFrame(of range: NSRange) -> NSRect? {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager,
              let start = content.location(layoutManager.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: max(range.length, 1)) ?? Optional(start),
              let textRange = NSTextRange(location: start, end: end) else { return nil }
        layoutManager.ensureLayout(for: textRange)
        guard let fragment = layoutManager.textLayoutFragment(for: start) else { return nil }
        return fragment.layoutFragmentFrame.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// Re-highlights after a user edit.
    func highlightEdits() {
        guard let storage = textStorage, let edited = pendingHighlight else { return }
        pendingHighlight = nil
        guard storage.length <= Self.highlightLimit else { return }
        if storage.length <= Self.fullHighlightLimit {
            highlightAll()
        } else {
            let range = (storage.string as NSString).paragraphRange(for: NSIntersectionRange(edited, NSRange(location: 0, length: storage.length)))
            LeoSyntaxHighlighter.apply(to: highlightSink, text: storage.string, language: language, in: range)
        }
        assertTextKit2()
    }

    private func highlightAll() {
        let text = string
        let whole = NSRange(location: 0, length: (text as NSString).length)
        let language = whole.length <= Self.highlightLimit ? language : .plainText
        LeoSyntaxHighlighter.apply(to: highlightSink, text: text, language: language, in: whole)
    }

    /// At least as tall as the visible area, so a click below a short
    /// file's last line still lands in the text.
    func fillVisibleHeight() {
        guard let height = enclosingScrollView?.contentSize.height, minSize.height != height else { return }
        minSize = NSSize(width: 0, height: height)
        sizeToFit()
    }

    // MARK: - Undo (own stack)

    override var undoManager: UndoManager? { documentUndoManager }

    @objc func undo(_ sender: Any?) {
        documentUndoManager.undo()
    }

    @objc func redo(_ sender: Any?) {
        documentUndoManager.redo()
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)):
            item.title = documentUndoManager.undoMenuItemTitle
            return isEditable && documentUndoManager.canUndo
        case #selector(redo(_:)):
            item.title = documentUndoManager.redoMenuItemTitle
            return isEditable && documentUndoManager.canRedo
        default:
            return super.validateMenuItem(item)
        }
    }
}
