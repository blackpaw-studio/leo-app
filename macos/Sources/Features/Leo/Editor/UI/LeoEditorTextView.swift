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
    static let maxRevealRounds = 6

    /// The buffer this view shows (the text, its undo, colours and line
    /// index). Every view made by `make` has one; a bare `init(frame:)` view
    /// gets a private, unattached one.
    var buffer: LeoEditorBuffer { viewStack?.buffer ?? fallbackBuffer }
    private lazy var fallbackBuffer = LeoEditorBuffer()
    /// This view's content storage, layout manager and paragraph delegate.
    private(set) var viewStack: LeoEditorViewStack?

    var language: LeoEditorLanguage {
        get { buffer.language }
        set { buffer.language = newValue }
    }

    /// The file's extension, which picks TSX over TypeScript.
    var fileExtension: String? {
        get { buffer.fileExtension }
        set { buffer.fileExtension = newValue }
    }

    var theme: LeoSyntaxTheme { buffer.theme }
    /// The buffer's: one undo stack per document, shared by its views.
    var documentUndoManager: UndoManager { buffer.undoManager }
    /// The selection when the pending user edit began.
    private var selectionBeforeEdit: NSRange?
    /// Whether a user edit in this view is between `shouldChangeText` and
    /// `didChangeText` (the selection it moves is the edit's, not the user's).
    var isMakingUserEdit: Bool { selectionBeforeEdit != nil }
    /// Announces the buffer's character edits to this view's helpers (the
    /// find bar); stays the same across a move to another buffer.
    let editObserver = LeoTextEditObserver()
    /// Line starts of the text: the gutter, and later the status bar, ask
    /// it which line an offset is on.
    var lineIndex: LeoLineIndex { buffer.lineIndex }
    /// Called after `lineIndex` changed (the gutter's width follows it).
    var onLineIndexChange: (() -> Void)?
    /// Called when this view takes focus (an editor group learns it is the
    /// one tab commands act on).
    var onBecomeFirstResponder: (() -> Void)?
    /// Several carets (engine M2): editor tabs only. Off, the view keeps
    /// AppKit's one selection and nothing is intercepted.
    var isMultiCursorEnabled = false {
        didSet {
            guard isMultiCursorEnabled != oldValue else { return }
            multiCursor?.caretOverlay.removeAll()
            multiCursor = isMultiCursorEnabled ? LeoMultiCursorController(textView: self) : nil
        }
    }
    /// The carets' owner while multi-cursor is enabled.
    private(set) var multiCursor: LeoMultiCursorController?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            onBecomeFirstResponder?()
            multiCursor?.caretOverlay.focusDidChange(hasFocus: true)
        }
        return became
    }
    /// Picks and drives the highlighter (tree-sitter, regex, or none).
    var highlighting: LeoEditorHighlighting { buffer.highlighting }
    /// The content storage's delegate: displays paragraphs decorated (syntax
    /// colour today, projection later) without touching the storage.
    var paragraphDecorations: LeoParagraphDecorations? { viewStack?.decorations }
    /// The find bar's matches, drawn behind the text (`drawBackground`).
    var findHighlights = LeoFindHighlights() {
        didSet { if findHighlights != oldValue { needsDisplay = true } }
    }

    /// The replace preview's struck matches in this view, made on first use.
    var decorations: LeoEditorDecorations {
        if let decorationsIfMade { return decorationsIfMade }
        let made = LeoEditorDecorations(textView: self)
        decorationsIfMade = made
        return made
    }
    private(set) var decorationsIfMade: LeoEditorDecorations?
    /// The band `preview(line:)` shows, installed on first use.
    var previewBand: LeoReloadHighlightOverlay {
        if let previewBandIfMade { return previewBandIfMade }
        let made = makePreviewBand()
        previewBandIfMade = made
        return made
    }
    private(set) var previewBandIfMade: LeoReloadHighlightOverlay?

    /// Syntax colours: the spans paragraphs are displayed with.
    var syntaxDecorator: LeoSyntaxDecorator { buffer.syntaxDecorator }

    /// Builds the TextKit 2 stack explicitly (content storage, layout
    /// manager, container, then the view) and attaches it to `buffer` (a
    /// new, empty one by default); `textLayoutManager` is never nil. The
    /// view is configured before the buffer's storage is attached, so
    /// nothing it sets rewrites the shared text (spike Gotcha 8).
    static func make(
        contentStorage: NSTextContentStorage? = nil, buffer: LeoEditorBuffer? = nil
    ) -> (NSScrollView, LeoEditorTextView) {
        let buffer = buffer ?? LeoEditorBuffer()
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let storage = contentStorage ?? LeoEditorContentStorage()
        storage.textStorage = NSTextStorage()
        let layoutManager = NSTextLayoutManager()
        storage.addTextLayoutManager(layoutManager)
        storage.primaryTextLayoutManager = layoutManager
        let container = NSTextContainer(size: NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.textContainer = container
        let style = LeoProjectionStyle(font: buffer.theme.font, foldClosingText: buffer.theme.plainColor)
        let stack = LeoEditorViewStack(contentStorage: storage, layoutManager: layoutManager, style: style)

        let textView = LeoEditorTextView(frame: NSRect(origin: .zero, size: scrollView.contentSize), textContainer: container)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.viewStack = stack
        stack.bind(textView: textView, scrollView: scrollView)
        textView.configure(theme: buffer.theme)
        scrollView.documentView = textView
        buffer.attach(stack)
        return (scrollView, textView)
    }

    private func configure(theme: LeoSyntaxTheme) {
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
        textContainerInset = baseTextContainerInset
        font = theme.font
        textColor = theme.plainColor
        backgroundColor = .textBackgroundColor
        typingAttributes = [.font: theme.font, .foregroundColor: theme.plainColor]
        setAccessibilityLabel("Editor")
    }

    /// Shows `buffer` from now on (another document in this tab).
    func show(_ buffer: LeoEditorBuffer) {
        guard let viewStack, viewStack.buffer !== buffer else { return }
        // A selection in the old text may not exist in the new one.
        setSelectedRange(NSRange(location: 0, length: 0))
        // Previews were of the old text's lines and ranges.
        decorationsIfMade?.clear()
        clearPreview()
        buffer.attach(viewStack)
    }

    /// The buffer edited characters (from any view, or from outside):
    /// called once every view has the edit.
    func bufferDidEdit(_ edit: LeoTextEditObserver.Edit, lineIndexChanged: Bool) {
        editObserver.emit(edit)
        if lineIndexChanged { onLineIndexChange?() }
        // The overlay's carets move with the text: placed on the next layout pass.
        if multiCursor != nil { needsLayout = true }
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
    var highlightSink: LeoDisplayAttributeSink { buffer.highlightSink }

    /// The composition ended: colour the pass that was held back, and apply
    /// a load that waited for it.
    override func unmarkText() {
        super.unmarkText()
        buffer.compositionMayHaveEnded()
    }

    /// Replaces the whole text (a newly opened or reloaded file), keeping
    /// a caret where the selection began, if it still fits: the new text
    /// may be unrelated, so a selection over it would be meaningless.
    func load(_ text: String, keepingSelection: Bool) {
        multiCursor?.collapse()
        let location = keepingSelection ? selectedRange().location : 0
        load(text, selecting: NSRange(location: location, length: 0))
        if !keepingSelection { scrollToBeginningOfDocument(nil) }
    }

    /// Keeps the selection inside the text (after a reload replaced it),
    /// widened to whole composed characters. Several carets collapse to the
    /// primary first: the new text may be unrelated to where they were.
    func clampSelection() {
        multiCursor?.collapse()
        select(selectedRange(), in: buffer.textStorage.mutableString)
    }

    /// Undoes a refused user edit: back to `text`, with the selection the
    /// edit replaced (typing collapses it to a caret).
    func revertEdit(to text: String) {
        let selection = selectionBeforeEdit ?? selectedRange()
        selectionBeforeEdit = nil
        load(text, selecting: selection)
        // The edit being refused is still finishing: once `textDidChange`
        // returns, the view moves its selection for it (the edit the shared
        // storage forwarded), so the restored selection is put back after.
        restoredSelection = selectedRange()
        DispatchQueue.main.async { [weak self] in self?.reapplyRestoredSelection() }
    }

    /// The selection `revertEdit` restored, until the refused edit has finished.
    private var restoredSelection: NSRange?

    private func reapplyRestoredSelection() {
        guard let restored = restoredSelection else { return }
        restoredSelection = nil
        if selectedRange() != restored { setSelectedRange(restored) }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        // At several carets, the controller types it at each.
        if multiCursor?.insertText(string, replacementRange: replacementRange) == true { return }
        super.insertText(string, replacementRange: replacementRange)
        reapplyRestoredSelection()
    }

    /// Sets `text` and selects `selection`, clamped to it and widened to
    /// whole composed characters (never half a surrogate pair).
    private func load(_ text: String, selecting selection: NSRange) {
        buffer.setText(text)
        highlighting.reload(language: language, fileExtension: fileExtension)
        select(selection, in: text as NSString)
        assertTextKit2()
    }

    /// Selects `selection` clamped to `nsText`, never half a surrogate pair.
    private func select(_ selection: NSRange, in nsText: NSString) {
        let location = min(selection.location, nsText.length)
        let clamped = NSRange(location: location, length: min(selection.length, nsText.length - location))
        let snapped = clamped.length > 0
            ? nsText.rangeOfComposedCharacterSequences(for: clamped)
            : NSRange(location: location < nsText.length ? nsText.rangeOfComposedCharacterSequence(at: location).location : location, length: 0)
        setSelectedRange(snapped)
    }

    /// Records the selection before the first step of a user edit (a
    /// compound one, like a smart substitution, asks more than once). A
    /// vetoed first step never reaches `didChangeText`, so it drops its
    /// own record.
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        revealHiddenText(touching: [affectedCharRange], replacements: replacementString.map { [$0] })
        let isFirstStep = selectionBeforeEdit == nil
        if isFirstStep { selectionBeforeEdit = selectedRange() }
        let allowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        if !allowed, isFirstStep { selectionBeforeEdit = nil }
        return allowed
    }

    /// An edit never lands in text this view hides: it is revealed first.
    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        revealHiddenText(touching: affectedRanges.map(\.rangeValue), replacements: replacementStrings)
        return super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
    }

    /// A caret coming to rest on a placeholder row reveals it (or asks the
    /// view's owner to); a selection end left inside hidden text moves out.
    /// A selection the user makes here (a click, Select All, a find) ends
    /// several carets (the controller tells it from its own mirroring).
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        multiCursor?.appKitSelectionDidChange()
        if !stillSelecting, !isSnappingSelection { selectionDidSettle() }
    }

    /// Set while the selection is moved out of hidden text: that move is
    /// not a new selection to settle.
    var isSnappingSelection = false

    /// The edit has landed (and `textDidChange` has run): forget it.
    override func didChangeText() {
        super.didChangeText()
        selectionBeforeEdit = nil
        buffer.compositionMayHaveEnded()
        assertTextKit2()
    }

    /// The inset the view is configured with. A gap above line 0 adds to it:
    /// TextKit ignores paragraph spacing before the first paragraph.
    var baseTextContainerInset = NSSize(width: 6, height: 8) {
        didSet { textContainerInset = NSSize(width: baseTextContainerInset.width, height: baseTextContainerInset.height + leadingGap) }
    }

    /// Empty space above the first line (a projection's gap before line 0).
    /// The inset applies below the text as well, which only adds scroll room.
    var leadingGap: CGFloat = 0 {
        didSet {
            guard leadingGap != oldValue else { return }
            textContainerInset = NSSize(width: baseTextContainerInset.width, height: baseTextContainerInset.height + leadingGap)
        }
    }

    /// Where `reveal` puts the caret, and the line it's on.
    struct Caret: Equatable {
        let location: Int
        let line: NSRange
    }

    /// Puts the caret on `line` (and `column`), 1-based, and scrolls to it.
    func reveal(line: Int, column: Int?) {
        let caret = Self.caret(line: line, column: column, in: string as NSString)
        // A jump into folded text opens it (a caret moved there steps past).
        revealHiddenText(holding: caret.location)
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
    var viewportCharacterRange: NSRange? { viewStack?.viewportCharacterRange }

    override func layout() {
        super.layout()
        highlighting.viewportMayHaveChanged()
        viewStack?.layoutOverlays()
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
        buffer.performEditing {
            for (range, replacement) in zip(ranges, replacements).reversed() {
                storage.replaceCharacters(in: range, with: replacement)
            }
        }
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
        case #selector(selectNextOccurrence(_:)):
            return multiCursor != nil
        default:
            return super.validateMenuItem(item)
        }
    }
}
