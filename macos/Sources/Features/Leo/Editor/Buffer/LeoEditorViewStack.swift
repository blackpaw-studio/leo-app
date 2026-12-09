import AppKit
import LeoKit

/// A view's content storage: one per view of a buffer. It counts the
/// character edits that reach it (a probe for the shared-buffer tests: a
/// closed view must get none, a live one exactly one per edit), and every
/// pass at all (a projection in one view must cause none in another).
final class LeoEditorContentStorage: NSTextContentStorage {
    private(set) var characterEdits = 0
    private(set) var processEditingCalls = 0
    /// Attribute-only passes that reached it outside an editing transaction
    /// (a probe: the layout managers aren't brought in step with those).
    private(set) var attributePassesOutsideTransaction = 0

    override func processEditing(
        for textStorage: NSTextStorage, edited editMask: NSTextStorageEditActions, range newCharRange: NSRange,
        changeInLength delta: Int, invalidatedRange invalidatedCharRange: NSRange
    ) {
        processEditingCalls += 1
        if !editMask.contains(.editedCharacters), !hasEditingTransaction { attributePassesOutsideTransaction += 1 }
        if editMask.contains(.editedCharacters) { characterEdits += 1 }
        super.processEditing(for: textStorage, edited: editMask, range: newCharRange, changeInLength: delta, invalidatedRange: invalidatedCharRange)
    }
}

/// One view of a buffer (decision 13): the view's own content storage,
/// paragraph-decorations delegate and layout manager, attached to the
/// buffer's one text storage. The text view owns it; it knows its views
/// weakly. Per-view display (the projection: hidden lines, gaps, line
/// bands) lives in `projectionDelegate`, composed into `decorations`.
@MainActor
final class LeoEditorViewStack {
    let contentStorage: NSTextContentStorage
    let layoutManager: NSTextLayoutManager
    /// The content storage's delegate (weak there, so held here).
    let decorations = LeoParagraphDecorations()
    /// This view's projection; never the buffer's or another view's.
    let projectionDelegate: LeoProjectionLayoutDelegate
    private(set) weak var textView: LeoEditorTextView?
    private(set) weak var scrollView: NSScrollView?
    /// The buffer this view shows; nil once closed.
    private(set) var buffer: LeoEditorBuffer?
    private var scrollObserver: NSObjectProtocol?
    /// The views filling this view's gaps, by gap id.
    var overlays: [String: LeoGapOverlayView] = [:]
    /// The user reached hidden text (the caret entered a placeholder row, or
    /// an edit touches hidden lines): the owner expands it (in a diff, on
    /// both sides), or keeps it (a fold the caret steps past). With no
    /// owner, the range expands in this view.
    var onRevealHidden: ((LeoRevealRequest) -> Void)?
    /// The owner's way to take several reveals of one keystroke at once (one model change for all of them);
    /// without it each goes to `onRevealHidden`.
    var onRevealHiddenBatch: (([LeoRevealRequest]) -> Void)?
    /// An editor tab's folds; nil in a view that doesn't fold (a diff).
    var foldController: LeoFoldController?
    /// The selection as it last settled, so a caret that lands in a fold
    /// can step past it in the direction it moved.
    var settledSelection: NSRange?
    /// Called after every overlay pass (each layout and scroll), so an owner
    /// can place views of its own over this view's gaps (a diff's headers).
    var onOverlaysLaidOut: (() -> Void)?
    /// Others called after every overlay pass, alongside `onOverlaysLaidOut`
    /// (a reload's highlight and annotation follow layout and scrolling).
    var layoutObservers: [UUID: () -> Void] = [:]
    /// Whether VoiceOver hears the placeholder rows as buttons; an owner that
    /// puts its own control over them (a diff's region row) turns this off.
    var exposesPills = true
    /// A projection applied while an input method composes: it lands when
    /// the composition ends, moved with the text meanwhile.
    var heldProjection: (projection: LeoTextProjection, lineStyles: LeoLineStyles)? {
        didSet { heldRevision &+= 1 }
    }
    private(set) var heldRevision = 0
    /// Projections put on screen (a probe: a keystroke that reveals many folds shows once).
    var projectionShows = 0
    /// The placeholder rows VoiceOver was last given, kept while their range
    /// stays so it keeps its place.
    var pillElements: [LeoPillAccessibilityElement] = []

    /// Character edits that reached this view's content storage (a probe:
    /// a closed view gets none, a live one exactly one per edit).
    var characterEdits: Int { (contentStorage as? LeoEditorContentStorage)?.characterEdits ?? 0 }

    init(contentStorage: NSTextContentStorage, layoutManager: NSTextLayoutManager, style: LeoProjectionStyle) {
        self.contentStorage = contentStorage
        self.layoutManager = layoutManager
        projectionDelegate = LeoProjectionLayoutDelegate(contentStorage: contentStorage, style: style)
        contentStorage.delegate = decorations
        decorations.setViewDecorators([projectionDelegate])
        decorations.elementFilter = projectionDelegate
        layoutManager.delegate = projectionDelegate
        projectionDelegate.lineIndex = { [weak self] in self?.buffer?.lineIndex ?? Self.emptyLineIndex }
        projectionDelegate.inlinePresentation = { [weak self] hidden in
            self?.foldController?.presentation(of: hidden) ?? .plain(hidden)
        }
    }

    private static let emptyLineIndex = LeoLineIndex("")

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
            MainActor.assumeIsolated {
                self?.buffer?.highlighting.viewportMayHaveChanged()
                self?.layoutOverlays()
            }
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

    /// Called by the buffer as it attaches or detaches the stack. Another
    /// text gets no projection and no overlays: its lines are not the old
    /// text's, and a gap id there ("hunk-0") is a different gap.
    func didAttach(to buffer: LeoEditorBuffer?) {
        let isNewText = buffer !== self.buffer
        if isNewText {
            projectionDelegate.reset()
            heldProjection = nil
            settledSelection = nil
            textView?.leadingGap = 0
            overlays.values.forEach { $0.removeFromSuperview() }
            overlays = [:]
        }
        self.buffer = buffer
        if isNewText { foldController?.bufferDidChange() }
        layoutOverlays()
    }

    /// Calls `handler` after every overlay pass until the returned cancel runs.
    func observeLayout(_ handler: @escaping () -> Void) -> () -> Void {
        let id = UUID()
        layoutObservers[id] = handler
        return { [weak self] in MainActor.assumeIsolated { self?.layoutObservers[id] = nil } }
    }

    /// Makes this view display `range` again (a colour or a projection
    /// change): narrow ranges only (spike Gotcha 1).
    func refresh(_ range: NSRange) {
        LeoParagraphDecorations.refresh(range, in: contentStorage)
    }
}
