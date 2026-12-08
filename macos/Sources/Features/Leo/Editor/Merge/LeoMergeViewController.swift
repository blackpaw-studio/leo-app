import AppKit
import Combine
import LeoKit

/// The resolve view (06c, plan step 9): Compare… turns the tab into it. The
/// agent's version and yours, read-only, sit side by side over the Result,
/// editable, which is what Save Merge writes. The three are aligned chunk by
/// chunk (`LeoMergeLayout`'s spacers) and scroll as one; the arrows between
/// the top two pick a conflict's side, and typing inside a conflict in the
/// Result resolves it too. Cancel leaves the document exactly as it was:
/// nothing here touches its buffer until Save Merge has written.
@MainActor
final class LeoMergeViewController: NSViewController {
    struct Dependencies {
        /// Merges (base, yours, the agent's); nil when cancelled.
        var makeSession: @Sendable (_ base: String, _ mine: String, _ theirs: String) async -> LeoMergeSession?
        /// The clock "saved 40 s ago" is read against.
        var now: @Sendable () -> Date

        /// Merges off the main actor, cancelled with the view.
        static let live = Self(
            makeSession: { base, mine, theirs in
                await LeoMergeViewController.detached { try? LeoMergeSession(base: base, mine: mine, theirs: theirs) }
            },
            now: { Date() }
        )
    }

    /// What moved on since the merge was made: Update re-merges with both.
    enum Staleness: Equatable {
        /// The agent's file changed again.
        case theirs
        /// Yours: typing in another pane showing the file.
        case mine
    }

    /// Why the view went away. The tab shows its text again in every case.
    enum Exit: Equatable {
        /// Cancel, or the conflict ended some other way (Keep Mine from the
        /// menu, the file deleted, a newer change that isn't text).
        case cancelled
        /// Save Merge wrote the Result (or, offline, adopted it pending).
        case merged
        /// The footer's Keep Mine and Take Agent's: the tab runs them.
        case keepMine
        case takeAgents
    }

    static let hint = "For each conflict, pick a side with the arrows or edit the result."
    static let updateTitle = "Update \u{00B7} discards your edits in Result"
    static let editedElsewhereText = "You edited this file in another tab"

    let document: LeoEditorDocument
    let label: LeoAgentEditLabel
    var onExit: ((Exit) -> Void)?
    /// The Result: a scratch buffer, never the document's.
    let resultBuffer: LeoEditorBuffer
    let saveMergeButton = NSButton(title: "Save Merge", target: nil, action: nil)
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    let updateButton = NSButton(title: LeoMergeViewController.updateTitle, target: nil, action: nil)
    let keepMineButton = NSButton(title: "Keep Mine", target: nil, action: nil)
    let takeAgentsButton = NSButton(title: "Take Agent\u{2019}s", target: nil, action: nil)
    private(set) var agentPane: LeoDiffSide?
    private(set) var yoursPane: LeoDiffSide?
    private(set) var resultPane: LeoDiffSide?
    let dependencies: Dependencies
    let agentBuffer: LeoEditorBuffer
    let yoursBuffer: LeoEditorBuffer
    let gutter = LeoMergeArrowGutter()
    let chrome = LeoMergeChrome()
    var editor: LeoMergeResultEditor?
    var scrollSync: LeoDiffScrollSync?
    /// The Result's chunk notes, by chunk.
    var chunkLabels: [Int: LeoAgentAnnotationOverlay] = [:]
    /// Where the panes go once the merge is made.
    var panesHost: NSView?
    /// The size the panes were last sized for.
    var shownSize: NSSize?
    var hasRevealedConflict = false
    /// What the last Save Merge said, under the footer (a failure).
    private var note: String?
    /// Yours or the agent's file changed since the merge was made: Update, not Save.
    private(set) var staleness: Staleness?
    var isStale: Bool { staleness != nil }
    private var hasExited = false
    /// Focus was asked for before the Result existed.
    private var wantsFocus = false
    private var isRevealScheduled = false
    /// Loading, saving or updating: one at a time.
    private var work: Task<Void, Never>?
    private var documentSubscription: AnyCancellable?
    /// Edits to yours from anywhere else: another pane showing the file.
    private var editsSubscription: AnyCancellable?

    init(document: LeoEditorDocument, label: LeoAgentEditLabel, dependencies: Dependencies = .live) {
        self.document = document
        self.label = label
        self.dependencies = dependencies
        let language = document.language
        let fileExtension = document.buffer.fileExtension
        agentBuffer = LeoEditorBuffer(text: document.theirsText ?? "", language: language, fileExtension: fileExtension)
        yoursBuffer = LeoEditorBuffer(text: document.text, language: language, fileExtension: fileExtension)
        resultBuffer = LeoEditorBuffer(text: "", language: language, fileExtension: fileExtension)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = makeView()
        documentSubscription = document.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.documentChanged() }
        editsSubscription = document.buffer.textEdits.sink { [weak self] _ in self?.documentChanged() }
        load()
        refreshChrome()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard editor != nil else { return }
        if view.bounds.size != shownSize {
            shownSize = view.bounds.size
            showLayout()
        }
        if !hasRevealedConflict { scheduleFirstReveal() }
    }

    /// Opens on the first conflict, once the panes have their sizes: the
    /// panes' scroll views get theirs after this view's layout pass, so on
    /// the next turn.
    private func scheduleFirstReveal() {
        guard !isRevealScheduled else { return }
        isRevealScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isRevealScheduled = false
            guard !hasRevealedConflict, let result = resultPane, result.scrollView.contentView.bounds.height > 0 else { return }
            hasRevealedConflict = true
            revealFocusedConflict()
        }
    }

    // MARK: - State

    var session: LeoMergeSession? { editor?.session }

    /// ⌘S while the merge is open: nothing is saved, the header pulses and VoiceOver says why.
    func flashHeader() {
        chrome.header.flash()
        NSAccessibility.post(
            element: view, notification: .announcementRequested,
            userInfo: [.announcement: "Save Merge to save; \(headerText)", .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    /// "Resolve <file> · N changes merged automatically · M conflicts left".
    var headerText: String {
        let title = "Resolve \(document.displayName)"
        return session.map { "\(title) \u{00B7} \($0.summary)" } ?? title
    }

    /// "<agent> changed the file again" or "You edited this file in another
    /// tab", while the merge is out of date.
    var changedAgainText: String? {
        switch staleness {
        case .theirs: label.mergeChangedAgainText
        case .mine: Self.editedElsewhereText
        case nil: nil
        }
    }

    /// Every conflict has a side or an edit, the merge is of the agent's
    /// version on disk, and nothing else is under way.
    var canSaveMerge: Bool {
        guard let session, isIdle, !isStale else { return false }
        return session.canSave && document.diskState == .changed
    }

    /// Nothing under way, and still showing: arrows and typing are taken.
    var isIdle: Bool { work == nil && !hasExited }

    /// Level passes the panes' scroll sync has run (tests).
    var levelPasses: Int { scrollSync?.levelPasses ?? 0 }

    func arrowButton(for id: LeoMergeResult.ConflictID, taking side: LeoMergeSession.Side) -> NSButton? {
        gutter.arrow(for: id, taking: side)
    }

    func isArrowFilled(for id: LeoMergeResult.ConflictID, taking side: LeoMergeSession.Side) -> Bool {
        gutter.arrow(for: id, taking: side)?.isFilled ?? false
    }

    /// Waits for the merge, a save or an update under way.
    func settle() async {
        while let work { await work.value }
    }

    /// Stops showing the texts; the tab calls it once the view is gone.
    func close() {
        work?.cancel()
        documentSubscription = nil
        editsSubscription = nil
        scrollSync = nil
        editor = nil
        for pane in [agentPane, yoursPane, resultPane] { pane?.close() }
        agentPane = nil
        yoursPane = nil
        resultPane = nil
    }

    /// Puts the caret in the Result; while the merge is still being made,
    /// takes focus from the text underneath and gives it once the Result shows.
    func focusResult() {
        guard let result = resultPane else {
            wantsFocus = true
            view.window?.makeFirstResponder(nil)
            return
        }
        wantsFocus = false
        view.window?.makeFirstResponder(result.textView)
    }

    // MARK: - Work

    private func load() {
        guard let theirs = document.theirsText else { return exit(.cancelled) }
        let (base, mine, make) = (document.baseText ?? "", document.text, dependencies.makeSession)
        run { [weak self] in
            guard let session = await make(base, mine, theirs), let self, !Task.isCancelled else { return }
            install(session)
        }
    }

    private func install(_ session: LeoMergeSession) {
        if let panes = makePanes() {
            (agentPane, yoursPane, resultPane) = (panes.agent, panes.yours, panes.result)
        }
        let editor = LeoMergeResultEditor(session: session, buffer: resultBuffer)
        editor.onChange = { [weak self] in self?.sessionChanged() }
        self.editor = editor
        sessionChanged()
        // Sizes the panes and opens on the first conflict.
        view.needsLayout = true
        if wantsFocus { focusResult() }
    }

    /// One operation at a time; the document is looked at again after it.
    private func run(_ operation: @escaping @MainActor () async -> Void) {
        guard work == nil else { return }
        work = Task { [weak self] in
            await operation()
            guard let self else { return }
            work = nil
            documentChanged()
            refreshChrome()
        }
        refreshChrome()
    }

    func sessionChanged() {
        showLayout()
        refreshChrome()
    }

    // MARK: - Actions

    @objc func cancelClicked() { exit(.cancelled) }

    @objc func keepMineClicked() { exit(.keepMine) }

    @objc func takeAgentsClicked() { exit(.takeAgents) }

    @objc func saveMergeClicked() {
        guard canSaveMerge, let session else { return NSSound.beep() }
        let result = resultBuffer.text
        assert(result == session.text, "the Result shows the session's text")
        note = nil
        run { [weak self] in
            guard let self else { return }
            finishSave(await document.saveMerge(result, mergedWith: session.theirs, mine: session.mine))
        }
    }

    /// Re-merges yours and the agent's as they are now.
    @objc func updateClicked() {
        guard isStale, let session, let theirs = document.theirsText else { return NSSound.beep() }
        let mine = document.text
        note = nil
        run { [weak self] in
            let updated = await Self.detached { () -> LeoMergeSession? in
                var updated = session
                return (try? updated.update(mine: mine, theirs: theirs)).map { updated }
            }
            guard let self, let updated, !Task.isCancelled, !hasExited else { return }
            agentBuffer.setText(theirs)
            yoursBuffer.setText(mine)
            staleness = nil
            editor?.update(to: updated)
        }
    }

    @objc func nextConflictClicked() {
        editor?.selectNextConflict()
        revealFocusedConflict()
    }

    @objc func previousConflictClicked() {
        editor?.selectPreviousConflict()
        revealFocusedConflict()
    }

    /// The first conflict nothing has resolved yet takes `side` (the capture fixture's arrow).
    func chooseFirstUnresolved(_ side: LeoMergeSession.Side) {
        guard let session, let id = session.conflicts.first(where: { session.resolutions[$0] == nil }) else { return }
        choose(side, for: id)
    }

    func choose(_ side: LeoMergeSession.Side, for id: LeoMergeResult.ConflictID) {
        guard isIdle else { return NSSound.beep() }
        editor?.choose(side, for: id)
    }

    private func finishSave(_ outcome: LeoEditorSaveOutcome) {
        switch outcome {
        case .saved, .pending:
            exit(.merged)
        case .conflict:
            // The conflict now shows the newer version: Update.
            break
        case .failed(let message):
            note = message
            document.dismissError()
        case .unchanged, .readOnly, .needsResolution:
            if document.diskState == .changed { note = "The merge wasn\u{2019}t saved. Try again." }
        }
    }

    // MARK: - The document

    /// The conflict ended some other way: the view goes. The agent's text
    /// or yours changed: the merge is out of date until Update.
    private func documentChanged() {
        guard !hasExited, work == nil else { return }
        guard document.diskState == .changed, let theirs = document.theirsText else { return exit(.cancelled) }
        let stale: Staleness? = session.flatMap { session in
            if session.theirs != theirs { return .theirs }
            return session.mine != document.text ? .mine : nil
        }
        if stale != staleness {
            staleness = stale
            refreshChrome()
        }
    }

    private func exit(_ reason: Exit) {
        guard !hasExited else { return }
        hasExited = true
        refreshChrome()
        onExit?(reason)
    }

    // MARK: - Chrome

    func refreshChrome() {
        guard isViewLoaded else { return }
        let session = session
        chrome.update(LeoMergeChrome.State(
            fileName: document.displayName, summary: session?.summary, conflictPosition: session?.conflictPosition,
            changedAgain: changedAgainText, note: note
        ))
        chrome.agentHeading.subtitle = agentSubtitle
        saveMergeButton.isEnabled = canSaveMerge
        // Accent-filled only while it can be used; disabled stays grey.
        saveMergeButton.bezelColor = canSaveMerge ? .controlAccentColor : nil
        updateButton.isEnabled = isStale && isIdle
        keepMineButton.isEnabled = isIdle
        takeAgentsButton.isEnabled = isIdle
        resultPane?.textView.isEditable = isIdle
        gutter.show(session.map(Self.marks) ?? [:])
        placeOverlays()
    }

    /// Each changed chunk's arrows.
    static func marks(_ session: LeoMergeSession) -> [Int: LeoMergeArrowGutter.Mark] {
        Dictionary(uniqueKeysWithValues: session.chunks.enumerated().compactMap { index, chunk in
            switch chunk.kind {
            case .unchanged: return nil
            case .mine: return (index, .merged(.mine))
            case .theirs: return (index, .merged(.theirs))
            case .both: return (index, .merged(nil))
            case .conflict(let id):
                let chosen: LeoMergeSession.Side? = switch session.resolutions[id] {
                case .mine?: .mine
                case .theirs?: .theirs
                case .edited?, nil: nil
                }
                return (index, .conflict(id, chosen: chosen))
            }
        })
    }

    /// Runs `work` off the main actor, cancelled with the caller.
    nonisolated static func detached<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        let task = Task.detached(priority: .userInitiated, operation: work)
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }
}
