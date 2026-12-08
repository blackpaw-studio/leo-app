import AppKit
import Combine
import LeoKit

/// How one view shows its document's clean reloads (06a): the changed lines
/// tinted and fading, the caret and the scroll kept on the same logical lines
/// (through `LeoReloadMapping`, per view), the agent's annotation on the
/// caret line, and the "Reloaded" notice with Show Change and Undo Reload.
/// A huge file, or a diff past the cap, gets the notice only, and its caret
/// keeps its line number.
@MainActor
final class LeoReloadPresenter {
    struct Notice: Equatable {
        let label: LeoAgentEditLabel
        /// Lines the burst changed so far; nil when it can't say.
        let changedLines: Int?
        let canShowChange: Bool
        let canUndo: Bool

        /// What follows "Reloaded ·".
        var text: String { label.reloadSummary(changedLines: changedLines) }
    }

    /// How often the annotation's age is redrawn while it shows.
    static let ageInterval: Duration = .seconds(60)

    let highlight: LeoReloadHighlightOverlay
    let annotation = LeoAgentAnnotationOverlay()
    /// Up from a reload until the next edit of the buffer, or until another
    /// file becomes current here (orchestrator decision 4).
    private(set) var notice: Notice? {
        didSet { if notice != oldValue { onNoticeChange?(notice) } }
    }
    var onNoticeChange: ((Notice?) -> Void)?
    /// Show Change: the burst's before → after, to open in the tab.
    var onShowChange: ((LeoTextPairDiffViewController.Content) -> Void)?

    /// A line and a UTF-16 column in it.
    private struct Position {
        let line: Int
        let column: Int
    }

    /// The view as the reload found it.
    private struct Snapshot {
        let start: Position
        let end: Position
        let anchor: LeoEditorViewStack.ViewportAnchor?
    }

    private weak var textView: LeoEditorTextView?
    private let clock: LeoReloadClock
    private let label: () -> LeoAgentEditLabel
    private weak var document: LeoEditorDocument?
    private var subscriptions: Set<AnyCancellable> = []
    /// Set between a reload's start and its report: its own edit is no user edit.
    private var snapshot: Snapshot?
    /// The burst's first text and its latest, for Show Change, and whether
    /// that change is known to be past the diff cap (a burst of one reload
    /// whose diff was).
    private var burst: (start: String, latest: String, isTooLarge: Bool)?
    private var ageTask: Task<Void, Never>?
    private var selectionObserver: NSObjectProtocol?
    /// A selection change came inside an editing transaction: the
    /// annotation is laid out on the next main-actor turn, after the edit.
    private var isAnnotationRefreshPending = false

    init(textView: LeoEditorTextView, clock: LeoReloadClock = .live, label: @escaping () -> LeoAgentEditLabel) {
        self.textView = textView
        self.clock = clock
        self.label = label
        highlight = LeoReloadHighlightOverlay(clock: clock)
        highlight.install(in: textView)
        annotation.install(in: textView)
        selectionObserver = NotificationCenter.default.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: textView, queue: nil
        ) { [weak self] _ in MainActor.assumeIsolated { self?.selectionDidChange() } }
        // The view owns its stack and this presenter's owner owns the view: they go together.
        _ = textView.viewStack?.observeLayout { [weak self] in
            self?.highlight.layoutBands()
            self?.refreshAnnotation()
        }
    }

    deinit {
        if let selectionObserver { NotificationCenter.default.removeObserver(selectionObserver) }
    }

    /// Shows `document`'s reloads from now on. Another file becoming current
    /// ends the burst the notice was showing.
    func bind(_ document: LeoEditorDocument?) {
        guard document !== self.document else { return }
        endBurst()
        subscriptions = []
        snapshot = nil
        highlight.clear()
        self.document = document
        guard let document else { return refreshAnnotation() }
        let edits = document.agentEdits
        edits.stamp = { [label, clock] in (label().writer, clock.now()) }
        document.reloadWillApply.sink { [weak self] in self?.willReload() }.store(in: &subscriptions)
        document.reloads.sink { [weak self] report in self?.didReload(report) }.store(in: &subscriptions)
        document.buffer.textEdits.sink { [weak self] _ in self?.textDidEdit() }.store(in: &subscriptions)
        document.$diskState.removeDuplicates().sink { [weak self] state in
            if state != .inSync { self?.endBurst() }
        }.store(in: &subscriptions)
        edits.changes.sink { [weak self] in self?.refreshAnnotation() }.store(in: &subscriptions)
        refreshAnnotation()
    }

    /// The notice goes, and the next reload starts a burst of its own (Undo
    /// still takes this one back while it is the latest edit).
    func endBurst() {
        guard notice != nil || burst != nil else { return }
        notice = nil
        burst = nil
        document?.endReloadBurst()
    }

    /// Undo Reload: the text from before the burst comes back, unsaved
    /// against the agent's version (plan decision 3), as ⌘Z would.
    func undoReload() {
        guard notice?.canUndo == true, let undoManager = document?.buffer.undoManager,
              undoManager.canUndo, undoManager.undoActionName == LeoEditorBuffer.reloadActionName else { return NSSound.beep() }
        undoManager.undo()
    }

    /// Show Change: the burst's before → after, read-only, in the tab.
    func showChange() {
        guard notice?.canShowChange == true, let burst, let document else { return }
        onShowChange?(LeoTextPairDiffViewController.Content(
            title: label().changeTitle(fileName: document.displayName), oldText: burst.start, newText: burst.latest,
            language: document.language, fileExtension: document.buffer.fileExtension, isTooLarge: burst.isTooLarge
        ))
    }

    // MARK: - Reloads

    private func willReload() {
        guard let textView, let index = document?.buffer.lineIndex else { return }
        let selection = textView.selectedRange()
        snapshot = Snapshot(
            start: Self.position(of: selection.location, in: index), end: Self.position(of: NSMaxRange(selection), in: index),
            anchor: textView.viewStack?.viewportAnchor(line: nil)
        )
    }

    private func didReload(_ report: LeoReloadReport) {
        let snapshot = snapshot
        self.snapshot = nil
        let diff = report.isHuge ? nil : report.reloadDiff
        if let snapshot { restore(snapshot, through: diff) }
        if let diff, !diff.isTooLarge {
            highlight.show(diff.changedNewLines)
        } else {
            highlight.clear()
        }
        showNotice(for: report)
        refreshAnnotation()
    }

    /// The caret (each end of the selection) and the top line go to where
    /// their lines went: through the diff, or -- without one -- the same
    /// line number, clamped.
    private func restore(_ snapshot: Snapshot, through diff: LeoReloadDiff?) {
        guard let textView, let buffer = document?.buffer else { return }
        let index = buffer.lineIndex
        let map: (Int) -> Int = { line in
            diff.map { LeoReloadMapping.mapPosition(line, through: $0) } ?? min(line, max(index.lineCount - 1, 0))
        }
        let text = buffer.textStorage.mutableString
        let start = Self.offset(of: Position(line: map(snapshot.start.line), column: snapshot.start.column), in: index, text: text)
        let end = max(Self.offset(of: Position(line: map(snapshot.end.line), column: snapshot.end.column), in: index, text: text), start)
        textView.setSelectedRange(NSRange(location: start, length: end - start))
        if let anchor = snapshot.anchor {
            textView.viewStack?.reanchor(LeoEditorViewStack.ViewportAnchor(line: map(anchor.line), offset: anchor.offset))
        }
    }

    private func showNotice(for report: LeoReloadReport) {
        let joins = burst.map { $0.latest == report.oldText && $0.start == report.burstStartText } ?? false
        let previous = joins ? notice?.changedLines : 0
        let count = previous.flatMap { previous in report.changedLineCount.map { previous + $0 } }
        burst = (report.burstStartText, report.newText, !joins && report.reloadDiff?.isTooLarge == true)
        notice = Notice(label: label(), changedLines: count, canShowChange: !report.isHuge, canUndo: report.isUndoable)
    }

    /// Any edit but a reload's own is the user's (or an undo): the notice goes.
    private func textDidEdit() {
        guard snapshot == nil else { return }
        endBurst()
    }

    // MARK: - Annotation

    /// Laying the annotation out reads layout fragments, which must never
    /// happen inside an editing transaction (a reload's own selection
    /// change lands there): such a change refreshes it once the edit is done.
    private func selectionDidChange() {
        guard textView?.textLayoutManager?.textContentManager?.hasEditingTransaction == true else { return refreshAnnotation() }
        guard !isAnnotationRefreshPending else { return }
        isAnnotationRefreshPending = true
        Task { [weak self] in
            guard let self else { return }
            isAnnotationRefreshPending = false
            refreshAnnotation()
        }
    }

    private func refreshAnnotation() {
        guard let textView, let document,
              let range = document.agentEdits.annotation(onLine: document.buffer.lineIndex.line(at: textView.selectedRange().location))
        else {
            annotation.hide()
            return keepAgeCurrent(false)
        }
        let line = document.buffer.lineIndex.line(at: textView.selectedRange().location)
        let text = LeoAgentEditLabel.annotationText(writer: range.agent, age: clock.now().timeIntervalSince(range.timestamp))
        annotation.show(text, afterLine: line, in: textView)
        keepAgeCurrent(true)
    }

    /// Redraws the age every `ageInterval` while an annotation shows.
    private func keepAgeCurrent(_ isShown: Bool) {
        guard isShown else {
            ageTask?.cancel()
            ageTask = nil
            return
        }
        guard ageTask == nil else { return }
        let clock = clock
        ageTask = Task { [weak self] in
            while true {
                do { try await clock.sleep(Self.ageInterval) } catch { return }
                guard let self, !Task.isCancelled else { return }
                refreshAnnotation()
            }
        }
    }

    // MARK: - Positions

    private static func position(of offset: Int, in index: LeoLineIndex) -> Position {
        let line = index.line(at: offset)
        return Position(line: line, column: offset - (index.range(ofLine: line)?.lowerBound ?? 0))
    }

    /// `position`'s offset, its column clamped to the line's text (before
    /// its terminator) and never inside a composed character.
    private static func offset(of position: Position, in index: LeoLineIndex, text: NSString) -> Int {
        guard let range = index.range(ofLine: position.line) else { return text.length }
        var end = min(range.upperBound, text.length)
        while end > range.lowerBound, let scalar = UnicodeScalar(text.character(at: end - 1)), CharacterSet.newlines.contains(scalar) {
            end -= 1
        }
        let offset = min(range.lowerBound + position.column, end)
        return offset < text.length ? text.rangeOfComposedCharacterSequence(at: offset).location : offset
    }
}
