import AppKit
import Combine
import LeoKit

/// One open file's text, shared by every view of it (decision 13): one
/// `NSTextStorage` and, with it, the undo manager, the colour spans and the
/// highlighter that writes them, the line index and the dirty state. Each
/// view is a `LeoEditorViewStack` with its own content storage, fed every
/// edit by the buffer's fan-out. External edits (a load or reload) wait out
/// any view's input-method composition.
@MainActor
final class LeoEditorBuffer {
    let textStorage = NSTextStorage()
    let undoManager = UndoManager()
    let theme: LeoSyntaxTheme
    var language: LeoEditorLanguage
    /// The file's extension, which picks TSX over TypeScript.
    var fileExtension: String?
    /// Line starts, updated inside each edit before any view sees it.
    private(set) var lineIndex = LeoLineIndex("")
    /// Whether the text differs from what was last saved (or loaded).
    private(set) var isDirty = false
    /// Called after `isDirty` flips.
    var onDirtyChange: ((Bool) -> Void)?
    /// Called after every character edit, once every view has it.
    var onTextEdit: ((LeoTextEditObserver.Edit) -> Void)?
    /// Every character edit, once every view has it, for any number of
    /// observers (a diff view of the file recomputes after a pause).
    let textEdits = PassthroughSubject<LeoTextEditObserver.Edit, Never>()

    /// Ranges whose colour changed, for views of other texts that borrow them (the inline diff).
    let highlightChanges = PassthroughSubject<NSRange, Never>()

    /// The colour spans every view's paragraphs are displayed with.
    private(set) lazy var syntaxDecorator = LeoSyntaxDecorator(theme: theme)
    /// Picks and drives the highlighter (tree-sitter, regex, or none).
    private(set) lazy var highlighting = LeoEditorHighlighting(buffer: self)
    /// The sink highlighters write colours through.
    private(set) lazy var highlightSink = LeoDisplayAttributeSink(
        decorator: syntaxDecorator,
        isComposing: { [weak self] in self?.hasMarkedText ?? false },
        refresh: { [weak self] range in self?.highlightsDidChange(in: range) }
    )

    private let fanOut = LeoStorageFanOut()
    private var stacks: [WeakStack] = []
    /// The text last saved or loaded; nil when nothing on disk matches it.
    private var savedText: NSString?
    /// A load that waits for a composition to end, and what runs as it lands.
    private var pendingExternalText: (text: String, willApply: (() -> Void)?)?
    private var isHighlightingStarted = false
    /// The reloads since the last edit (and since `endReloadBurst`): the
    /// text before the first, and the undo target only their undo actions
    /// use -- a new one per burst -- so replacing the previous reload's
    /// action can never remove the user's own, or an earlier burst's.
    private var reloadBurst: (start: String, target: LeoReloadUndoTarget)?
    /// While a reload's own edit is forwarded (it doesn't end the burst).
    private var isApplyingReload = false
    private var isHighlightEditsScheduled = false
    /// Whether the edit being forwarded moved a line start.
    private var lineIndexChanged = false
    /// The edits `performBatch` is making, last to first: the storage
    /// reports them as one, but each view's projection, folds and carets
    /// follow each on its own.
    private var pendingBatch: [LeoLineEdit]?

    private struct WeakStack {
        weak var value: LeoEditorViewStack?
    }

    init(text: String = "", language: LeoEditorLanguage = .plainText, fileExtension: String? = nil, theme: LeoSyntaxTheme = .system()) {
        self.language = language
        self.fileExtension = fileExtension
        self.theme = theme
        textStorage.setAttributedString(NSAttributedString(string: text, attributes: baseAttributes))
        lineIndex = LeoLineIndex(text)
        savedText = text as NSString
        fanOut.textStorage = textStorage
        fanOut.willForward = { [unowned self] edit in MainActor.assumeIsolated { willForward(edit) } }
        fanOut.didForward = { [unowned self] edit in MainActor.assumeIsolated { didForward(edit) } }
        textStorage.textStorageObserver = fanOut
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: theme.font, .foregroundColor: theme.plainColor]
    }

    /// The text, as a Swift string (a copy: avoid per keystroke).
    var text: String { textStorage.string }

    var viewStacks: [LeoEditorViewStack] { stacks.compactMap(\.value) }

    /// Whether any view has input-method marked text: external edits wait.
    var hasMarkedText: Bool { viewStacks.contains { $0.textView?.hasMarkedText() == true } }

    /// Whether the fan-out still holds the storage's observer slot (a
    /// content storage attaching takes it; `attach` takes it back).
    var ownsStorageObserver: Bool { textStorage.textStorageObserver === fanOut }

    /// The viewports of the views, for the highlighter.
    var viewportCharacterRanges: [NSRange] { viewStacks.compactMap(\.viewportCharacterRange) }

    // MARK: - Views

    /// A new view of this buffer: its own content storage, layout manager
    /// and text view, configured before it is attached (spike Gotcha 8).
    /// The caller owns the views; the text view owns its stack.
    func makeViewStack() -> (NSScrollView, LeoEditorTextView) {
        LeoEditorTextView.make(buffer: self)
    }

    /// Shows this buffer in `stack`'s view, taking it from the buffer it
    /// showed before (if any).
    func attach(_ stack: LeoEditorViewStack) {
        guard stack.buffer !== self else { return }
        stack.buffer?.detach(stack, keepingStorage: true)
        stacks.removeAll { $0.value == nil }
        stacks.append(WeakStack(value: stack))
        stack.decorations.setBufferDecorators([syntaxDecorator])
        // Attaching makes the content storage the storage's (single, weak)
        // observer: take the slot back for the fan-out (spike Gotcha 2).
        stack.contentStorage.textStorage = textStorage
        textStorage.textStorageObserver = fanOut
        fanOut.add(stack.contentStorage)
        stack.didAttach(to: self)
        stack.textView?.typingAttributes = baseAttributes
        stack.textView?.onLineIndexChange?()
        if !isHighlightingStarted {
            isHighlightingStarted = true
            highlighting.reload(language: language, fileExtension: fileExtension)
        }
    }

    /// Stops forwarding edits to `stack`. Unless it is moving to another
    /// buffer, its content storage lets go of this text storage too.
    func detach(_ stack: LeoEditorViewStack, keepingStorage: Bool = false) {
        guard stack.buffer === self else { return }
        fanOut.remove(stack.contentStorage)
        stacks.removeAll { $0.value == nil || $0.value === stack }
        stack.didAttach(to: nil)
        stack.decorations.setBufferDecorators([])
        if !keepingStorage { stack.contentStorage.textStorage = NSTextStorage() }
        textStorage.textStorageObserver = fanOut
    }

    /// Lets go of every view still showing this buffer: the document is
    /// closing, and AppKit may keep a text view (and so its stack) alive
    /// after its window, which must not keep the buffer with it.
    func detachAllViews() {
        for stack in viewStacks { detach(stack) }
    }

    // MARK: - Edits

    /// Makes the storage hold `text` by editing only what differs, so the
    /// colours of untouched paragraphs survive. No undo, no user edit.
    func setText(_ text: String) {
        let change = LeoTextDiff.change(from: textStorage.mutableString, to: text as NSString)
        guard !change.isEmpty else { return }
        let inserted = (text as NSString).substring(with: change.new)
        undoManager.disableUndoRegistration()
        defer { undoManager.enableUndoRegistration() }
        performEditing {
            textStorage.replaceCharacters(in: change.old, with: NSAttributedString(string: inserted, attributes: baseAttributes))
        }
    }

    /// Makes the storage hold `text` as one undoable edit named `actionName`
    /// (only what differs is replaced, so the colours of untouched paragraphs
    /// survive). Every view's typing coalescing is broken first, so Undo takes
    /// back this edit alone. `isOwnGroup` also makes it an undo group of its
    /// own, never sharing one with an edit made earlier this run-loop pass.
    func replaceUndoably(with text: String, actionName: String, isOwnGroup: Bool = false) {
        let change = LeoTextDiff.change(from: textStorage.mutableString, to: text as NSString)
        guard !change.isEmpty else { return }
        if isOwnGroup { beginOwnUndoGroup() }
        replaceUndoably(change.old, with: (text as NSString).substring(with: change.new), actionName: actionName)
        if isOwnGroup { undoManager.endUndoGrouping() }
    }

    /// Opens an undo group of its own: an event's automatic group still
    /// open (an edit made this run-loop pass) is closed first, so undoing
    /// what follows never takes that edit back with it. Close it with
    /// `endUndoGrouping`.
    func beginOwnUndoGroup() {
        if undoManager.groupsByEvent, undoManager.groupingLevel == 1 { undoManager.endUndoGrouping() }
        undoManager.beginUndoGrouping()
    }

    private func replaceUndoably(_ range: NSRange, with string: String, actionName: String) {
        breakUndoCoalescing()
        let replaced = textStorage.mutableString.substring(with: range)
        let inverse = NSRange(location: range.location, length: (string as NSString).length)
        undoManager.registerUndo(withTarget: self) { buffer in
            MainActor.assumeIsolated { buffer.replaceUndoably(inverse, with: replaced, actionName: actionName) }
        }
        undoManager.setActionName(actionName)
        performEditing {
            textStorage.replaceCharacters(in: range, with: NSAttributedString(string: string, attributes: baseAttributes))
        }
    }

    /// Every view's typing coalescing ends: the next keystroke starts an
    /// undo step of its own.
    func breakUndoCoalescing() {
        for stack in viewStacks { stack.textView?.breakUndoCoalescing() }
    }

    /// Replaces `edit.range` with `edit.replacement` with undo registration
    /// off, inside every view's editing transaction: its caller registers
    /// the undo (the merge view's arrows, as one action of their own).
    func applyUnregistered(_ edit: LeoLineEdit) {
        undoManager.disableUndoRegistration()
        defer { undoManager.enableUndoRegistration() }
        performEditing {
            textStorage.replaceCharacters(
                in: NSRange(location: edit.range.lowerBound, length: edit.range.count),
                with: NSAttributedString(string: edit.replacement, attributes: baseAttributes))
        }
    }

    /// Registers `handler` as the undo of what its caller just did, named
    /// `actionName`. Outside undo and redo it is a group of its own (an
    /// event's group still open is closed first); inside, it is the inverse
    /// the undo manager is collecting.
    func registerUndo<Target: AnyObject>(withTarget target: Target, actionName: String, handler: @escaping @MainActor (Target) -> Void) {
        let isOwnGroup = !undoManager.isUndoing && !undoManager.isRedoing
        if isOwnGroup { beginOwnUndoGroup() }
        undoManager.registerUndo(withTarget: target) { target in MainActor.assumeIsolated { handler(target) } }
        undoManager.setActionName(actionName)
        if isOwnGroup { undoManager.endUndoGrouping() }
    }

    /// Runs `edit`, which changes the storage directly (not through a text
    /// view's typing), inside every view's editing transaction: otherwise a
    /// view adjusts its selection for the edit again a run-loop turn later.
    func performEditing(_ edit: () -> Void) {
        fanOut.performEditingTransaction(for: textStorage) {
            textStorage.beginEditing()
            edit()
            textStorage.endEditing()
        }
    }

    /// Makes `edits` (disjoint, last to first, each in the text before it)
    /// as one storage edit inside every view's editing transaction. The
    /// storage reports one edit spanning them all; each view's projection,
    /// folds and carets get them one by one instead, so a fold between two
    /// of them isn't treated as edited.
    func performBatch(_ edits: [LeoLineEdit]) {
        pendingBatch = edits
        defer { pendingBatch = nil }
        performEditing {
            for edit in edits {
                textStorage.replaceCharacters(
                    in: NSRange(location: edit.range.lowerBound, length: edit.range.count),
                    with: NSAttributedString(string: edit.replacement, attributes: baseAttributes))
            }
        }
    }

    /// A load or reload from outside the views: the text is replaced once
    /// (undo forgets what came before) and recoloured. While any view
    /// composes, it waits and applies when the composition ends (spike
    /// Gotcha 6); a later one replaces a waiting one. `willApply` runs just
    /// before the text lands (the document moves its saved text and disk
    /// version then, not while the load waits).
    ///
    /// Each view's projection moves with it like with any edit, but it is
    /// one wide replacement (everything between the first and last changed
    /// character): hidden ranges inside it are dropped, and gaps and bands
    /// inside it collapse onto its last line. Whoever owns a view's
    /// projection must apply it again once the new text has landed.
    func applyExternalText(_ text: String, willApply: (() -> Void)? = nil) {
        guard !hasMarkedText else {
            pendingExternalText = (text, willApply)
            return
        }
        pendingExternalText = nil
        willApply?()
        setText(text)
        undoManager.removeAllActions()
        if isHighlightingStarted { highlighting.reload(language: language, fileExtension: fileExtension) }
    }

    /// A reload from disk into a clean buffer that no view is composing in:
    /// one undo group of its own that restores the text before it (only what
    /// differs is replaced, so colours of untouched paragraphs survive), and
    /// `text` is then what is saved. A reload while a burst is under way (no
    /// edit since its last reload, and `endReloadBurst` not called) joins
    /// it: the previous reload's undo is replaced by one restoring the text
    /// from before the burst. Returns that text; nil, changing nothing,
    /// while a view composes (the caller treats that as an edit).
    @discardableResult
    func reloadUndoably(to text: String) -> String? {
        guard !hasMarkedText else { return nil }
        let current = self.text
        let burst = reloadBurst ?? (start: current, target: LeoReloadUndoTarget(buffer: self))
        // Saved first, so the edit leaves the buffer clean without a flip.
        savedText = text as NSString
        if text != current {
            if reloadBurst != nil { undoManager.removeAllActions(withTarget: burst.target) }
            reloadBurst = burst
            isApplyingReload = true
            defer { isApplyingReload = false }
            replaceForReload(with: text, undoTo: burst.start, target: burst.target)
        }
        updateDirty()
        return burst.start
    }

    /// The reload notice went: the next reload starts a burst of its own.
    func endReloadBurst() {
        reloadBurst = nil
    }

    /// The text last saved or loaded (the disk version the buffer is based
    /// on); nil when nothing on disk matches it.
    var savedString: String? { savedText.map { $0 as String } }

    static let reloadActionName = "Reload"

    /// Replaces the text with `text`, registering an undo (on `target`)
    /// that puts `previous` back, and its redo `text` again. Outside undo
    /// and redo it is a group of its own (`beginOwnUndoGroup`).
    private func replaceForReload(with text: String, undoTo previous: String, target: LeoReloadUndoTarget) {
        let change = LeoTextDiff.change(from: textStorage.mutableString, to: text as NSString)
        guard !change.isEmpty else { return }
        for stack in viewStacks { stack.textView?.breakUndoCoalescing() }
        if previous != text {
            let isOwnGroup = !undoManager.isUndoing && !undoManager.isRedoing
            if isOwnGroup { beginOwnUndoGroup() }
            undoManager.registerUndo(withTarget: target) { [target] _ in
                MainActor.assumeIsolated { target.buffer?.replaceForReload(with: previous, undoTo: text, target: target) }
            }
            undoManager.setActionName(Self.reloadActionName)
            if isOwnGroup { undoManager.endUndoGrouping() }
        }
        let inserted = (text as NSString).substring(with: change.new)
        performEditing {
            textStorage.replaceCharacters(in: change.old, with: NSAttributedString(string: inserted, attributes: baseAttributes))
        }
    }

    /// A view's composition may have ended: colour the pass that was held
    /// back, apply a load that waited, and show the projections that did.
    func compositionMayHaveEnded() {
        guard !hasMarkedText else { return }
        if let pending = pendingExternalText { applyExternalText(pending.text, willApply: pending.willApply) }
        if highlightSink.takeSkippedPass() { highlighting.repaintAll() }
        for stack in viewStacks { stack.compositionMayHaveEnded() }
    }

    /// The text matching the disk is now `text` (nil: nothing on disk
    /// matches the buffer, as after Keep Mine).
    func markSaved(_ text: String?) {
        savedText = text.map { $0 as NSString }
        updateDirty()
    }

    // MARK: - Colour

    /// The colour of `range` changed: every view regenerates those
    /// paragraphs (no storage edit, no undo, no display call).
    func highlightsDidChange(in range: NSRange) {
        highlightChanges.send(range)
        for stack in viewStacks { stack.refresh(range) }
    }

    // MARK: - Fan-out

    private func willForward(_ edit: LeoStorageFanOut.Edit) {
        guard edit.mask.contains(.editedCharacters) else { return }
        let change = LeoTextEditObserver.Edit(range: edit.range, delta: edit.delta)
        let previous = lineIndex
        let lineEdit = lineEdit(for: change)
        // Each view's projection moves with the text before its paragraphs
        // are regenerated, against the index as it was: a batch's edits one
        // at a time, each against the index the ones before it left.
        if let lineEdit {
            let parts = Self.parts(of: lineEdit, batch: pendingBatch)
            var index = previous
            for part in parts {
                for stack in viewStacks { stack.textWillChange(part, in: index) }
                // In place: only the first edit of the batch copies the index.
                index.apply(part)
            }
            lineIndex = index
        } else {
            lineIndex = LeoLineIndex(textStorage.mutableString as String)
        }
        lineIndexChanged = lineIndex != previous
        syntaxDecorator.applyEdit(range: change.range, delta: change.delta)
        highlighting.textEdited(change)
    }

    private func didForward(_ edit: LeoStorageFanOut.Edit) {
        guard edit.mask.contains(.editedCharacters) else { return }
        let change = LeoTextEditObserver.Edit(range: edit.range, delta: edit.delta)
        // Any edit but a reload's own (typing, undo, a load) ends the burst.
        if !isApplyingReload { reloadBurst = nil }
        updateDirty()
        for stack in viewStacks { stack.textView?.bufferDidEdit(change, lineIndexChanged: lineIndexChanged) }
        onTextEdit?(change)
        textEdits.send(change)
        scheduleHighlightEdits()
    }

    /// A view's own edits re-highlight from its `didChangeText`; an edit no
    /// view announces (an undo of a closed view's edit) still does, a turn
    /// later. A second call finds nothing pending.
    private func scheduleHighlightEdits() {
        guard !isHighlightEditsScheduled else { return }
        isHighlightEditsScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isHighlightEditsScheduled = false
            highlighting.highlightEdits()
        }
    }

    /// The storage edit as a replacement in the text before it, so the line
    /// index rescans only the replacement; nil if the index has drifted from
    /// the text (it is then rebuilt, and projections stay where they were).
    private func lineEdit(for edit: LeoTextEditObserver.Edit) -> LeoLineEdit? {
        let text = textStorage.mutableString
        let replaced = edit.range.length - edit.delta
        guard replaced >= 0, lineIndex.length - replaced + edit.range.length == text.length else { return nil }
        return LeoLineEdit(range: edit.range.location..<(edit.range.location + replaced), replacement: text.substring(with: edit.range))
    }

    /// The edits the storage's `edit` is made of: the batch being made, when
    /// it spans exactly what the storage reports (last to first, disjoint),
    /// otherwise the edit itself.
    static func parts(of edit: LeoLineEdit, batch: [LeoLineEdit]?) -> [LeoLineEdit] {
        guard let batch, batch.count > 1, let last = batch.first, let first = batch.last,
              first.range.lowerBound == edit.range.lowerBound,
              last.range.upperBound == edit.range.upperBound,
              zip(batch.dropFirst(), batch).allSatisfy({ earlier, later in earlier.range.upperBound <= later.range.lowerBound })
        else { return [edit] }
        return batch
    }

    private func updateDirty() {
        let dirty = savedText.map { !textStorage.mutableString.isEqual(to: $0 as String) } ?? true
        guard dirty != isDirty else { return }
        isDirty = dirty
        onDirtyChange?(dirty)
    }
}

/// The undo target of one burst of reloads (`LeoEditorBuffer.reloadUndoably`):
/// removing its actions removes those reloads' and nothing else.
@MainActor
final class LeoReloadUndoTarget {
    weak var buffer: LeoEditorBuffer?

    init(buffer: LeoEditorBuffer) {
        self.buffer = buffer
    }
}
