import AppKit
import LeoKit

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
    /// The file's extension, which picks TSX over TypeScript.
    var fileExtension: String?
    let theme = LeoSyntaxTheme.system()
    /// Set per document, so switching files never undoes into another file.
    var documentUndoManager = UndoManager()
    /// The selection when the pending user edit began.
    private var selectionBeforeEdit: NSRange?
    /// Shared by the highlighters: a storage has one delegate.
    private(set) var editObserver: LeoTextEditObserver?
    private var cancelEditTracking: (() -> Void)?
    /// Line starts of the text, kept current by the edit observer: the gutter,
    /// and later the status bar, ask it which line an offset is on.
    private(set) var lineIndex = LeoLineIndex("") {
        didSet { if lineIndex != oldValue { onLineIndexChange?() } }
    }
    /// Called after `lineIndex` changed (the gutter's width follows it).
    var onLineIndexChange: (() -> Void)?
    /// Picks and drives the highlighter (tree-sitter, regex, or none).
    private(set) lazy var highlighting = LeoEditorHighlighting(textView: self)
    /// The content storage's delegate: displays paragraphs decorated (syntax
    /// colour today, projection later) without touching the storage.
    private(set) var paragraphDecorations = LeoParagraphDecorations()
    /// The find bar's matches, drawn behind the text (`drawBackground`).
    var findHighlights = LeoFindHighlights() {
        didSet { if findHighlights != oldValue { needsDisplay = true } }
    }
    /// Syntax colours: the spans paragraphs are displayed with.
    private(set) lazy var syntaxDecorator = LeoSyntaxDecorator(theme: theme)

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
        textView.highlighting.observeScrolling(of: scrollView)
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
        paragraphDecorations.add(syntaxDecorator)
        textContentStorage?.delegate = paragraphDecorations
        if let storage = textContentStorage?.textStorage {
            let observer = LeoTextEditObserver(storage: storage)
            editObserver = observer
            cancelEditTracking = observer.observe { [weak self] edit in
                self?.apply(edit)
                self?.syntaxDecorator.applyEdit(range: edit.range, delta: edit.delta)
                self?.highlighting.textEdited(edit)
            }
        }
        setAccessibilityLabel("Editor")
    }

    deinit { cancelEditTracking?() }

    /// Brings `lineIndex` up to date with an edit just made, rescanning only
    /// the replacement; rebuilds it if the two have drifted apart.
    private func apply(_ edit: LeoTextEditObserver.Edit) {
        // The storage's own string: `string` would build a Swift String of the
        // whole file on every keystroke.
        guard let text = textStorage?.mutableString else { return }
        let replaced = edit.range.length - edit.delta
        guard replaced >= 0, lineIndex.length - replaced + edit.range.length == text.length else {
            lineIndex = LeoLineIndex(text as String)
            return
        }
        lineIndex = lineIndex.applying(LeoLineEdit(
            range: edit.range.location..<(edit.range.location + replaced), replacement: text.substring(with: edit.range)
        ))
    }

    /// Whether the view still runs on TextKit 2. Anything that touches
    /// `layoutManager` silently drops a view to TextKit 1, so this reads
    /// only the TextKit 2 objects.
    var isTextKit2: Bool { textLayoutManager != nil && textContentStorage != nil }

    /// Debug-build check, called after load, edit, revert, reveal, highlight
    /// and find.
    func assertTextKit2() {
        assert(isTextKit2, "LeoEditorTextView fell back to TextKit 1")
    }

    /// The sink highlighters write colours through.
    private(set) lazy var highlightSink = LeoDisplayAttributeSink(
        decorator: syntaxDecorator,
        isComposing: { [weak self] in self?.hasMarkedText() ?? false },
        refresh: { [weak self] range in
            guard let contentStorage = self?.textContentStorage else { return }
            LeoParagraphDecorations.refresh(range, in: contentStorage)
        }
    )

    /// The composition ended: colour the pass that was held back.
    override func unmarkText() {
        super.unmarkText()
        resumeHighlighting()
    }

    private func resumeHighlighting() {
        guard !hasMarkedText(), highlightSink.takeSkippedPass() else { return }
        highlighting.repaintAll()
    }

    /// Replaces the whole text (a newly opened or reloaded file), keeping
    /// a caret where the selection began, if it still fits: the new text
    /// may be unrelated, so a selection over it would be meaningless.
    func load(_ text: String, keepingSelection: Bool) {
        let location = keepingSelection ? selectedRange().location : 0
        load(text, selecting: NSRange(location: location, length: 0))
        if !keepingSelection { scrollToBeginningOfDocument(nil) }
    }

    /// Makes the storage hold `text` by editing only what differs, so the
    /// colours of the paragraphs a rewrite left alone survive it (the span
    /// model shifts with the edit; `string =` would replace, and so drop, all
    /// of it). Like `string =` it is no user edit: no undo, no change notice.
    private func replaceText(with text: String) {
        guard let storage = textStorage else { return string = text }
        let change = LeoTextDiff.change(from: storage.mutableString, to: text as NSString)
        guard !change.isEmpty else { return }
        let inserted = (text as NSString).substring(with: change.new)
        storage.replaceCharacters(in: change.old, with: NSAttributedString(
            string: inserted, attributes: [.font: theme.font, .foregroundColor: theme.plainColor]
        ))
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
        replaceText(with: text)
        highlighting.reload(language: language, fileExtension: fileExtension)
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
        resumeHighlighting()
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
        highlighting.highlightEdits()
        assertTextKit2()
    }

    /// The text's length in UTF-16 units.
    var textLength: Int { textContentStorage?.textStorage?.length ?? 0 }

    /// The characters TextKit 2 has in its viewport (nil before layout).
    var viewportCharacterRange: NSRange? {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager,
              let viewport = layoutManager.textViewportLayoutController.viewportRange else { return nil }
        let range = NSRange(viewport, provider: content)
        return range.length > 0 ? range : nil
    }

    override func layout() {
        super.layout()
        highlighting.viewportMayHaveChanged()
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        drawFindHighlights(in: rect)
    }

    /// Replaces each of `ranges` (ascending, disjoint) with the matching
    /// string, as one edit: one undo step, last to first so earlier ranges
    /// stay valid.
    func replace(_ ranges: [NSRange], with replacements: [String]) {
        guard !ranges.isEmpty, ranges.count == replacements.count, let storage = textStorage else { return }
        // The group opens before the edit is announced: that is when AppKit
        // registers the undo.
        documentUndoManager.beginUndoGrouping()
        defer { documentUndoManager.endUndoGrouping() }
        guard shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: replacements) else { return }
        storage.beginEditing()
        for (range, replacement) in zip(ranges, replacements).reversed() {
            storage.replaceCharacters(in: range, with: replacement)
        }
        storage.endEditing()
        // The caret goes after the last replacement, so a "next" search
        // starts past what was just inserted rather than inside it.
        if let last = zip(ranges, replacements).max(by: { $0.0.location < $1.0.location }) {
            let shift = zip(ranges, replacements).filter { $0.0.location < last.0.location }
                .reduce(0) { $0 + ($1.1 as NSString).length - $1.0.length }
            setSelectedRange(NSRange(location: last.0.location + shift + (last.1 as NSString).length, length: 0))
        }
        didChangeText()
        assertTextKit2()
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
