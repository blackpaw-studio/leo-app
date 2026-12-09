import AppKit
import LeoKit

/// One editor tab's folds (engine M2, plan step 4): it owns the view's
/// `LeoFoldModel`, takes fold ranges from the document's parse, and shows
/// the outermost folded ones through the view's projection, inline behind a
/// pill on each header row. Folding never touches the text, its undo, or
/// another view.
///
/// Reveal policy (plan decision 3): a pill click, VoiceOver's press, a
/// jump (a find match, go to line) and an edit that touches a fold open it;
/// a caret move that lands inside one steps past it and the fold stays.
/// The model never says "folded" while the view shows the text: a fold the
/// projection drops on its own (Return at the end of a header, deleting the
/// header) opens in the model too.
@MainActor
final class LeoFoldController {
    /// How long typing pauses before the ranges are asked for again.
    nonisolated static let pause: Duration = .milliseconds(300)

    /// Posted (object: the text view) whenever the folds change, so the
    /// gutter redraws its chevrons.
    nonisolated static let didChange = Notification.Name("studio.blackpaw.leo.foldsDidChange")

    private(set) var model = LeoFoldModel() {
        didSet {
            modelRevision &+= 1
            NotificationCenter.default.post(name: Self.didChange, object: stack?.textView)
        }
    }
    /// Bumped whenever the model is replaced.
    private var modelRevision = 0
    /// The model and shown-projection revisions at the last scan that found no fold the view dropped.
    private var cleanStamp: [Int]?
    private weak var stack: LeoEditorViewStack?
    private let source: LeoFoldRangeSource
    private let labels: LeoFoldLabels
    private let sleep: @MainActor (Duration) async throws -> Void
    /// Bumped by every edit and every new text: ranges asked for before it are stale.
    private var generation = 0
    /// The generation the model's ranges were parsed at; nil before any parse.
    private var rangesGeneration: Int?
    private var refreshTask: Task<Void, Never>?
    /// A projection fix-up waiting for the edit in progress to finish.
    private var isShowScheduled = false
    /// Full scans of the model against the shown projection (a probe: a keystroke at hundreds of carets does one).
    private(set) var reconcileScans = 0
    private var documentObserver: NSObjectProtocol?

    init(
        stack: LeoEditorViewStack, source: LeoFoldRangeSource, labels: LeoFoldLabels = .standard,
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.stack = stack
        self.source = source
        self.labels = labels
        self.sleep = sleep
        documentObserver = NotificationCenter.default.addObserver(
            forName: LeoEditorHighlighting.documentOpened, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let buffer = self.stack?.buffer, note.object as AnyObject? === buffer else { return }
                self.scheduleRefresh(after: nil)
            }
        }
    }

    deinit {
        refreshTask?.cancel()
        if let documentObserver { NotificationCenter.default.removeObserver(documentObserver) }
    }

    /// Gives `textView`'s view folds: it becomes the owner of the view's
    /// reveals, and its pills show the controller's labels.
    @discardableResult
    static func install(
        on textView: LeoEditorTextView, source: LeoFoldRangeSource? = nil,
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) -> LeoFoldController? {
        guard let stack = textView.viewStack else { return nil }
        let controller = LeoFoldController(stack: stack, source: source ?? .highlighting(of: stack), sleep: sleep)
        stack.foldController = controller
        stack.onRevealHidden = { [weak controller] request in controller?.reveal(request) }
        stack.onRevealHiddenBatch = { [weak controller] requests in controller?.reveal(requests) }
        controller.scheduleRefresh(after: nil)
        return controller
    }

    // MARK: - Commands

    /// Folds the innermost unfolded block holding `line` (0-based), once
    /// the ranges are current.
    func fold(at line: Int) async {
        await rangesReady()
        set(model.folding(at: line))
    }

    /// Opens the innermost folded block holding `line`.
    func unfold(at line: Int) {
        set(model.unfolding(at: line))
    }

    /// Folds or opens the block whose header is `startLine` (a chevron).
    func toggle(startLine: Int) {
        set(model.toggling(startLine: startLine))
    }

    /// Folds every block, once the whole text's ranges are current.
    func foldAll() async {
        await rangesReady()
        set(model.foldingAll())
    }

    func unfoldAll() {
        set(model.unfoldingAll())
    }

    /// Folds the innermost block holding the caret (Code Folding ▸ Fold).
    func foldAtCaret() async {
        guard let line = caretLine else { return }
        await fold(at: line)
    }

    /// Opens the innermost fold holding the caret (Code Folding ▸ Unfold).
    func unfoldAtCaret() {
        guard let line = caretLine else { return }
        unfold(at: line)
    }

    /// The line the primary caret is on.
    private var caretLine: Int? {
        guard let textView = stack?.textView, let buffer = stack?.buffer else { return nil }
        return buffer.lineIndex.line(at: textView.selectedRange().location)
    }

    // MARK: - Ranges

    /// Asks the parse for the text's ranges. A stale answer (an edit
    /// overtook it) changes nothing and asks again after the next pause. A
    /// fold stays only where its block still hides the same lines: one whose
    /// block changed shape opens rather than hide lines nobody folded.
    func refreshRanges() async {
        let asked = generation
        let result = await source.query()
        guard asked == generation else { return scheduleRefresh() }
        guard let result else {
            rangesGeneration = asked
            return set(LeoFoldModel())
        }
        guard !result.isStale else { return scheduleRefresh() }
        rangesGeneration = asked
        set(model.reparsed(with: result.ranges))
    }

    private func rangesReady() async {
        guard rangesGeneration != generation else { return }
        refreshTask?.cancel()
        refreshTask = nil
        await refreshRanges()
    }

    /// Asks for the ranges after `pause` (nil: right away), replacing any
    /// ask still waiting.
    private func scheduleRefresh(after pause: Duration? = LeoFoldController.pause) {
        refreshTask?.cancel()
        let sleep = sleep
        refreshTask = Task { [weak self] in
            if let pause {
                do { try await sleep(pause) } catch { return }
            }
            guard !Task.isCancelled else { return }
            await self?.refreshRanges()
        }
    }

    // MARK: - Showing

    private func set(_ next: LeoFoldModel) {
        model = next
        show()
    }

    /// Puts the model's projection on screen, if it isn't there already.
    private func show() {
        guard let stack else { return }
        let projection = model.projection(labels: labels)
        guard projection != stack.intendedProjection else { return }
        stack.apply(projection)
        stack.textView?.assertTextKit2()
        if stack.projection == projection { moveCaretsOutOfFolds() }
    }

    /// Every caret end a fold just hid goes to the end of the fold's header
    /// line, the primary and any others alike (carets that meet there merge),
    /// so typing never lands in hidden text or opens the fold it went into.
    private func moveCaretsOutOfFolds() {
        guard let stack, let textView = stack.textView, let buffer = stack.buffer else { return }
        let index = buffer.lineIndex
        let projection = stack.projection
        let visible = { (offset: Int) -> Int in
            guard case .hidden(let fold) = projection.role(ofLine: index.line(at: offset)), fold.presentation == .inline else { return offset }
            return stack.headerEnd(of: fold, in: index)
        }
        if let carets = textView.multiCursor, carets.selection.isMulti {
            let selection = carets.selection
            let moved = selection.carets.map { LeoCaret(anchor: visible($0.anchor), head: visible($0.head), goalX: $0.goalX) }
            guard moved != selection.carets else { return }
            carets.setSelection(LeoMultiSelection(moved, primary: moved[selection.primaryIndex]))
            return
        }
        let ranges = textView.selectedRanges.map(\.rangeValue)
        let moved = ranges.map { range in
            let start = visible(range.location)
            return NSRange(location: start, length: max(visible(NSMaxRange(range)) - start, 0))
        }
        guard moved != ranges else { return }
        textView.setSelectedRanges(moved.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
    }

    // MARK: - From the view

    /// Several reveals of one keystroke: for an edit, every fold they hold opens in one model change
    /// (opening rebuilds the model, so one per reveal is a rebuild per caret). Other reasons go one by one.
    func reveal(_ requests: [LeoRevealRequest]) {
        guard requests.allSatisfy({ $0.reason == .edit }) else { return requests.forEach(reveal) }
        let hidden = requests.map(\.hidden.lines).sorted { $0.lowerBound < $1.lowerBound }
        model = model.opening(model.foldedRanges.filter { range in
            // The first hidden range ending after the fold's first hidden line (they are disjoint and ascending).
            let lines = range.hiddenLines
            var low = 0
            var high = hidden.count
            while low < high {
                let mid = (low + high) / 2
                if hidden[mid].upperBound <= lines.lowerBound { low = mid + 1 } else { high = mid }
            }
            return low < hidden.count && hidden[low].lowerBound < lines.upperBound
        })
    }

    /// The user reached folded text (decision 3).
    func reveal(_ request: LeoRevealRequest) {
        let hidden = request.hidden.lines
        switch request.reason {
        case .selection(isUserMove: true):
            // The caret steps past the fold; it stays shut.
            return
        case .pointer:
            let exact = model.foldedRanges.filter { $0.hiddenLines == hidden }
            set(model.opening(exact.isEmpty ? model.foldedRanges.filter { $0.hiddenLines.overlaps(hidden) } : exact))
        case .edit:
            // The view opens the whole range at once, inner folds and all.
            model = model.opening(model.foldedRanges.filter { $0.hiddenLines.overlaps(hidden) })
        case .selection(isUserMove: false):
            let lines = request.lines
            set(model.opening(model.foldedRanges.filter { $0.hiddenLines.overlaps(lines.lowerBound..<(lines.upperBound + 1)) }))
        }
    }

    /// The text is about to change by `edit` (`lines` indexes it before),
    /// after the view's projection moved with it; `shownBefore` is what the
    /// view meant to show before. Folds follow their text; one the view
    /// dropped (its header was split off or deleted) opens, and the ranges
    /// are asked for again once typing pauses.
    func textWillChange(_ edit: LeoLineEdit, in lines: LeoLineIndex, shownBefore: LeoTextProjection) {
        generation += 1
        // An edit that keeps line numbers (typing within a line) moves no fold: the model stays as it is, so
        // a keystroke at hundreds of carets doesn't rebuild it for each.
        if !model.isEmpty, !LeoLineShift(edit, in: lines).keepsLineNumbers { model = model.applying(edit, in: lines) }
        if !model.folded.isEmpty || !shownBefore.hiddenRanges.isEmpty {
            reconcile(touched: !shownBefore.hiddenRanges(touchedBy: edit, in: lines).isEmpty)
        }
        scheduleRefresh()
    }

    /// Opens every fold whose lines the view no longer hides. When that
    /// leaves the model showing something else (an edit in another view
    /// grew a fold, so its label changed), the view takes the model's
    /// projection once the edit has finished.
    private func reconcile(touched: Bool) {
        guard let stack else { return }
        let shown = stack.intendedProjection
        // The answer depends only on the model and the shown projection: while neither has been replaced
        // since a scan that found nothing, there is nothing to find.
        let stamp = [modelRevision] + stack.intendedProjectionStamp
        let visible: [LeoFoldRange]
        if cleanStamp == stamp {
            visible = []
        } else {
            reconcileScans += 1
            visible = model.foldedRangesNotHidden(by: shown)
            cleanStamp = visible.isEmpty ? stamp : nil
        }
        if !visible.isEmpty { model = model.opening(visible) }
        guard touched || !visible.isEmpty, !isShowScheduled else { return }
        isShowScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isShowScheduled = false
            show()
        }
    }

    /// The view shows another text: its folds were the old text's.
    func bufferDidChange() {
        generation += 1
        rangesGeneration = nil
        model = LeoFoldModel()
        scheduleRefresh(after: nil)
    }

    // MARK: - Presentation

    /// How the fold behind an inline range reads: its label, the closing
    /// text that folded with it, and its body's line count.
    func presentation(of hidden: LeoTextProjection.HiddenRange) -> LeoFoldPresentation? {
        guard let range = model.range(startingAt: hidden.lines.lowerBound - 1), range.hiddenLines == hidden.lines else { return nil }
        return LeoFoldPresentation(
            pill: hidden.placeholder, closingText: range.hidesClosingLine ? closingText(ofLine: range.endLine) : nil,
            bodyLines: range.bodyLineCount
        )
    }

    private func closingText(ofLine line: Int) -> String? {
        guard let buffer = stack?.buffer, let range = buffer.lineIndex.range(ofLine: line) else { return nil }
        let text = buffer.textStorage.mutableString.substring(with: NSRange(location: range.lowerBound, length: range.count))
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension LeoFoldModel {
    /// The folded ranges, by header.
    var foldedRanges: [LeoFoldRange] {
        ranges.filter { folded.contains($0.startLine) }
    }

    /// The range whose header is `line` (ranges are sorted by header).
    func range(startingAt line: Int) -> LeoFoldRange? {
        var low = 0
        var high = ranges.count
        while low < high {
            let mid = (low + high) / 2
            if ranges[mid].startLine < line { low = mid + 1 } else { high = mid }
        }
        return low < ranges.count && ranges[low].startLine == line ? ranges[low] : nil
    }

    /// The same model with `ranges` open.
    func opening(_ ranges: [LeoFoldRange]) -> LeoFoldModel {
        guard !ranges.isEmpty else { return self }
        return LeoFoldModel(ranges: self.ranges, folded: folded.subtracting(ranges.map(\.startLine)))
    }

    /// The model for freshly parsed `newRanges`: a fold stays only where a
    /// range starts on its header and hides the same lines.
    func reparsed(with newRanges: [LeoFoldRange]) -> LeoFoldModel {
        let next = reconciled(with: newRanges)
        let kept = next.folded.filter { start in
            guard let old = range(startingAt: start), let new = next.range(startingAt: start) else { return false }
            return old.hiddenLines == new.hiddenLines
        }
        return kept == next.folded ? next : LeoFoldModel(ranges: next.ranges, folded: kept)
    }
}
