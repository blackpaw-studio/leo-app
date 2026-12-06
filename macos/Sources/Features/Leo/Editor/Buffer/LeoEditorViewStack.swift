import AppKit

/// A view's content storage: one per view of a buffer. It counts the
/// character edits that reach it (a probe for the shared-buffer tests: a
/// closed view must get none, a live one exactly one per edit).
final class LeoEditorContentStorage: NSTextContentStorage {
    private(set) var characterEdits = 0

    override func processEditing(
        for textStorage: NSTextStorage, edited editMask: NSTextStorageEditActions, range newCharRange: NSRange,
        changeInLength delta: Int, invalidatedRange invalidatedCharRange: NSRange
    ) {
        if editMask.contains(.editedCharacters) { characterEdits += 1 }
        super.processEditing(for: textStorage, edited: editMask, range: newCharRange, changeInLength: delta, invalidatedRange: invalidatedCharRange)
    }
}

/// One view of a buffer (decision 13): the view's own content storage,
/// paragraph-decorations delegate and layout manager, attached to the
/// buffer's one text storage. The text view owns it; it knows its views
/// weakly. Per-view display (M2's folds and gaps) goes in `decorations`.
@MainActor
final class LeoEditorViewStack {
    let contentStorage: NSTextContentStorage
    let layoutManager: NSTextLayoutManager
    /// The content storage's delegate (weak there, so held here).
    let decorations = LeoParagraphDecorations()
    private(set) weak var textView: LeoEditorTextView?
    private weak var scrollView: NSScrollView?
    /// The buffer this view shows; nil once closed.
    private(set) var buffer: LeoEditorBuffer?
    private var scrollObserver: NSObjectProtocol?

    /// Character edits that reached this view's content storage (a probe:
    /// a closed view gets none, a live one exactly one per edit).
    var characterEdits: Int { (contentStorage as? LeoEditorContentStorage)?.characterEdits ?? 0 }

    init(contentStorage: NSTextContentStorage, layoutManager: NSTextLayoutManager) {
        self.contentStorage = contentStorage
        self.layoutManager = layoutManager
        contentStorage.delegate = decorations
    }

    deinit {
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        // The content storage outlives the view (spike Gotcha 4): it must
        // leave the fan-out, or it keeps paying for every edit.
        MainActor.assumeIsolated { close() }
    }

    func bind(textView: LeoEditorTextView, scrollView: NSScrollView) {
        self.textView = textView
        self.scrollView = scrollView
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.buffer?.highlighting.viewportMayHaveChanged() }
        }
    }

    /// The characters this view has laid out in its viewport (nil before layout).
    var viewportCharacterRange: NSRange? {
        guard let viewport = layoutManager.textViewportLayoutController.viewportRange else { return nil }
        let range = NSRange(viewport, provider: contentStorage)
        return range.length > 0 ? range : nil
    }

    /// Stops this view receiving the buffer's edits. Idempotent.
    func close() {
        buffer?.detach(self)
    }

    /// Called by the buffer as it attaches or detaches the stack.
    func didAttach(to buffer: LeoEditorBuffer?) {
        self.buffer = buffer
    }

    /// Makes this view display `range` again (a colour or, in M2, a
    /// projection change): narrow ranges only (spike Gotcha 1).
    func refresh(_ range: NSRange) {
        LeoParagraphDecorations.refresh(range, in: contentStorage)
    }
}
