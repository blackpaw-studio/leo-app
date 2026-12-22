import AppKit
import Combine
import LeoKit

/// One file's side-by-side diff (05a): the old version, read-only, beside the
/// new one, which is the row's shared document for a working-tree file. Both
/// are engine views aligned by `LeoSideBySideLayout`'s projections, scrolled
/// together, with hunk headers across both sides.
///
/// The pinned Changes tab hosts it through `init(dependencies:)` and
/// `load(path:)`. It re-applies its projections on every diff refresh and
/// whenever the document's text is replaced from disk. An edit in any view of
/// the document re-diffs it `recomputeDelay` after the last keystroke, on a
/// detached task, and not at all while the view is out of a window.
final class LeoDiffViewController: NSViewController {
    struct Metrics {
        static let standard = Metrics()
        var headerHeight: CGFloat = 30
        var dividerWidth: CGFloat = 1
    }

    let dependencies: LeoDiffViewDependencies
    private let metrics: Metrics
    private(set) var content: LeoDiffContent?
    private(set) var oldSide: LeoDiffSide?
    private(set) var newSide: LeoDiffSide?
    private(set) var layout: LeoSideBySideLayout?
    private(set) var hunks: [LeoHunk] = []
    /// Collapse Unchanged Lines (the scope menu's toggle).
    var collapsesUnchanged = true {
        didSet { if collapsesUnchanged != oldValue { relayout() } }
    }

    /// How the file's two versions show: beside each other, or as one stack.
    enum ViewMode { case sideBySide, inline }

    private(set) var viewMode = ViewMode.sideBySide
    private(set) lazy var inline = LeoInlineDiffViewController(
        host: LeoInlineDiffViewController.Host(
            expandRegion: { [weak self] in self?.expandRegion($0) },
            makeOrigins: { [weak self] in self?.currentOrigins(for: $0) },
            makeCommentOverlays: { [weak self] parent in self?.makeInlineCommentOverlays(parent: parent) },
            openComment: { [weak self] side, line in self?.openComment(side: side, line: line) }),
        headerHeight: metrics.headerHeight)
    let fileHeader = LeoDiffFileHeaderView()
    private let body = NSView()
    private let divider = NSBox()
    private let headerLayer = LeoDiffHeaderLayer()
    /// Holds the header layer above the horizontal scrollers' row.
    private var headerLayerBottom: NSLayoutConstraint?
    private let messageLabel = NSTextField(labelWithString: "")
    private let messageActions = LeoDiffMessageActionsView()
    private let loadingView = LeoDiffLoadingView()
    /// The one-line message shown in place of a diff (nil while a diff shows).
    private var shownMessage: String?
    private(set) var headerViews: [LeoDiffHunkHeaderView] = []
    /// One row per collapsed unchanged run, over both sides' placeholder rows.
    private var regionRows: [(region: LeoSideBySideLayout.Region, view: LeoDiffRegionRowView)] = []
    var origins: LeoDiffOrigins?
    private var commentGaps: [LeoSideBySideLayout.Comment] = []
    /// Boxes and cards the layout has no row for (Hide Whitespace, or a re-diff, dropped their line):
    /// listed with the outdated ones instead of vanishing with their words.
    private var unplacedComments: Set<UUID> = []
    /// The file's diff as this view shows it: git's, with the hunks worked out from the texts on screen.
    /// Comments are found in it again, so unsaved edits move them with their lines.
    private var shownDiff: LeoFileDiff?
    /// The diff on screen and what it was worked out from: a change in comment heights alone reuses it.
    private var shownComputation: (input: LeoDiffInput, result: LeoDiffComputation)?
    /// What the shown file has for comments: cards and boxes below their lines, and the outdated ones.
    private(set) var commentItems = LeoCommentItems()
    /// The file the comments are of (also while a message shows instead of its diff).
    private var commentPath: String?
    /// The "Discard this comment?" sheet is up (one at a time).
    private var isAskingToDiscard = false
    private let outdatedStrip = NSStackView()
    private lazy var outdatedStripHeight = outdatedStrip.heightAnchor.constraint(equalToConstant: 0)
    private lazy var commentOverlays = LeoCommentOverlays(
        parent: headerLayer, strip: outdatedStrip, agent: { [weak self] in self?.model.session.agent ?? "" }, actions: commentActions)
    private var commentWidth: CGFloat = 0
    private var commentSubscription: AnyCancellable?
    private var scrollSync: LeoDiffScrollSync?
    /// Blame answers kept across header rebuilds (a re-diff after an edit).
    private var blames = LeoDiffBlameCache()
    /// Naming the headers' declarations from the grammar.
    private var symbolsTask: Task<Void, Never>?
    private var contentSubscriptions: Set<AnyCancellable> = []
    private var modelSubscription: AnyCancellable?
    /// The sides' longest lines (UTF-16 units), measured at each layout.
    private var longestLines = (old: 0, new: 0)
    private var loadGeneration = 0
    private var loadTask: Task<Void, Never>?
    /// A hunk action that was pressed and is running.
    private var actionTask: Task<Void, Never>?
    private var isRelayoutScheduled = false
    /// Reverts hunks into the document, and the notice it shows.
    let reverter = LeoHunkReverter()
    let noticeView = LeoDiffNoticeView()
    /// The worktree text the shown hunks were computed from (Revert's `shown`).
    private(set) var shownText: String?
    /// Reads HEAD and the index again after a git action, a commit or a refresh of the review:
    /// the one off-main refresh (a newer trigger drops the one in flight).
    var gitTextsTask: Task<Void, Never>?
    /// The line Open in Editor goes to from the notice.
    var revertNoticeLine: Int?

    init(dependencies: LeoDiffViewDependencies, metrics: Metrics = .standard) {
        self.dependencies = dependencies
        self.metrics = metrics
        super.init(nibName: nil, bundle: nil)
        // A published value arrives before the model stores it: the hop reads the stored state.
        commentSubscription = dependencies.model.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshComments()
                self?.updateLoadingStrip()
            }
    }

    required init?(coder: NSCoder) { nil }

    var path: String? { content?.file.path }
    /// The pause after an edit before the diff is worked out again.
    static let recomputeDelay: Duration = .milliseconds(150)
    /// Diffs worked out again after edits, since the view was created (tests).
    private(set) var recomputeCount = 0
    /// Layouts worked out on the main actor (tests: a git refresh must not cause one).
    private(set) var relayoutCount = 0
    /// Passes that levelled the two sides, for the current sides (tests).
    var levelPasses: Int { scrollSync?.levelPasses ?? 0 }
    /// Bumps on every edit and every layout from the main actor: a diff
    /// worked out from an older snapshot is dropped.
    private var editGeneration = 0
    private var recomputeTask: Task<Void, Never>?
    /// The handoff of the shown document's unsaved edits to an editor tab, in flight.
    private var keepEditsTask: Task<Void, Never>?
    /// The document whose edits an editor tab already holds.
    private var keptDocument: ObjectIdentifier?
    /// An edit landed while the view was out of a window.
    private var needsRecompute = false

    /// Why no diff is shown, while one isn't.
    var messageText: String? { shownMessage }
    /// The loading skeleton shows (08c): the file's diff hasn't arrived.
    var isShowingSkeleton: Bool { !loadingView.isHidden }
    var loadingTitle: String { loadingView.titleText }
    var loadingCount: String { loadingView.countText }
    /// The buttons under the message: Open, Load anyway.
    var messageActionButtons: [String] {
        guard !messageActions.isHidden else { return [] }
        return [messageActions.loadAnywayButton, messageActions.openButton].filter { !$0.isHidden }.map(\.title)
    }
    func pressMessageAction(_ title: String) {
        let button = [messageActions.loadAnywayButton, messageActions.openButton].first { $0.title == title && !$0.isHidden }
        button?.performClick(nil)
    }
    private var model: LeoChangesModel { dependencies.model }

    // MARK: - Views

    override func loadView() {
        let root = LeoDiffRootView()
        root.onWindowChange = { [weak self] in self?.windowDidChange() }
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center
        messageLabel.isHidden = true
        divider.boxType = .separator
        headerLayer.clipsToBounds = true
        body.clipsToBounds = true
        outdatedStrip.orientation = .vertical
        outdatedStrip.alignment = .centerX
        outdatedStrip.spacing = 8
        outdatedStrip.setAccessibilityLabel("Outdated comments")
        outdatedStrip.isHidden = true
        for subview in [fileHeader, outdatedStrip, body] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(subview)
        }
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(messageLabel)
        messageActions.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(messageActions)
        loadingView.translatesAutoresizingMaskIntoConstraints = false
        loadingView.isHidden = true
        body.addSubview(loadingView)
        NSLayoutConstraint.activate([
            loadingView.topAnchor.constraint(equalTo: body.topAnchor),
            loadingView.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            loadingView.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            loadingView.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            messageActions.centerXAnchor.constraint(equalTo: body.centerXAnchor),
            messageActions.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: 10),
            fileHeader.topAnchor.constraint(equalTo: root.topAnchor),
            fileHeader.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            fileHeader.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            outdatedStrip.topAnchor.constraint(equalTo: fileHeader.bottomAnchor),
            outdatedStrip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            outdatedStrip.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            outdatedStripHeight,
            body.topAnchor.constraint(equalTo: outdatedStrip.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            messageLabel.centerXAnchor.constraint(equalTo: body.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: body.centerYAnchor),
        ])
        fileHeader.onPrevious = { [weak self] in self?.showPreviousHunk() }
        fileHeader.onNext = { [weak self] in self?.showNextHunk() }
        fileHeader.onViewed = { [weak self] in self?.toggleViewed() }
        fileHeader.onOpen = { [weak self] in self?.openInEditor() }
        messageActions.onOpen = { [weak self] in self?.openInEditor() }
        messageActions.onLoadAnyway = { [weak self] in
            guard let self, let path = commentPath else { return }
            Task { await self.model.loadAnyway(path) }
        }
        fileHeader.onMode = { [weak self] in self?.setViewMode($0 == 1 ? .inline : .sideBySide) }
        addChild(inline)
        inline.view.translatesAutoresizingMaskIntoConstraints = false
        inline.view.isHidden = true
        body.addSubview(inline.view)
        NSLayoutConstraint.activate([
            inline.view.topAnchor.constraint(equalTo: body.topAnchor),
            inline.view.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            inline.view.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            inline.view.trailingAnchor.constraint(equalTo: body.trailingAnchor),
        ])
        noticeView.isHidden = true
        noticeView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(noticeView)
        NSLayoutConstraint.activate([
            noticeView.topAnchor.constraint(equalTo: fileHeader.bottomAnchor, constant: 8),
            noticeView.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            noticeView.widthAnchor.constraint(lessThanOrEqualTo: root.widthAnchor, constant: -32),
        ])
        noticeView.onAction = { [weak self] in self?.noticeAction() }
        noticeView.onClose = { [weak self] in self?.reverter.dismiss() }
        reverter.onNoticeChange = { [weak self] in self?.showNotice($0) }
        view = root
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // A card's height follows the width it wraps to.
        if abs(commentWidthEstimate() - commentWidth) > 1 { refreshComments() }
        guard viewMode == .sideBySide else { return }
        sizeSides()
        positionHeaders()
    }

    // MARK: - Loading

    /// Loads `path` from the model's change set and shows it; a newer load
    /// supersedes this one.
    func load(path: String) async {
        loadGeneration += 1
        let generation = loadGeneration
        loadTask?.cancel()
        let task = Task { [weak self, dependencies] in
            let (load, acquired) = await LeoDiffLoader.load(path: path, dependencies: dependencies)
            guard let self, generation == loadGeneration, !Task.isCancelled else {
                if let acquired { await dependencies.documents.release(acquired) }
                return
            }
            switch load {
            case .content(let content): show(content)  // takes over the load's hold
            case .message(let message): showMessage(message, path: path)
            }
        }
        loadTask = task
        await task.value
    }

    /// Shows `content` now. A document in it comes with one hold on it
    /// (`LeoDiffDocuments.acquire`), which the view keeps until it shows
    /// something else or closes.
    func show(_ content: LeoDiffContent) {
        _ = view
        let previousDocument = self.content?.heldDocument
        // Another file's blame answers aren't this one's.
        if content.file.path != self.content?.file.path || content.root != self.content?.root {
            blames = LeoDiffBlameCache()
            reverter.dismiss()
        }
        tearDownSides()
        if let previousDocument { releaseLater(previousDocument) }
        keptDocument = nil
        self.content = content
        hideMessage()
        fileHeader.show(
            path: content.file.path, oldPath: content.file.diff.oldPath, additions: content.file.additions, deletions: content.file.deletions)
        fileHeader.setViewed(model.isViewed(content.file.path))
        let language = LeoEditorLanguage(path: content.file.path)
        let fileExtension = (content.file.path as NSString).pathExtension
        let oldBuffer = LeoEditorBuffer(text: content.oldText, language: language, fileExtension: fileExtension)
        let newBuffer: LeoEditorBuffer = switch content.newSide {
        case .document(let document): document.buffer
        case .text(let text): LeoEditorBuffer(text: text, language: language, fileExtension: fileExtension)
        }
        let old = LeoDiffSide(side: .old, buffer: oldBuffer, isEditable: false)
        let new = LeoDiffSide(side: .new, buffer: newBuffer, isEditable: isNewSideEditable())
        install(old: old, new: new)
        subscribe(to: content)
        commentPath = content.file.path
        refreshComments(relayout: false)
        relayout(rebuildingHeaders: true)
    }

    /// No texts to show side by side: just why.
    private func showMessage(_ message: String, path: String) {
        _ = view
        if let document = content?.heldDocument { releaseLater(document) }
        tearDownSides()
        content = nil
        layout = nil
        hunks = []
        inline.clear()
        let file = model.files.first { $0.path == path }
        fileHeader.show(path: path, oldPath: file?.diff.oldPath, additions: file?.additions, deletions: file?.deletions)
        fileHeader.setViewed(model.isViewed(path))
        shownMessage = message
        messageLabel.stringValue = message
        let note = file.flatMap { LeoFileNote.describe($0, sizes: model.binarySizes[$0.path]) }
        let isLoading = message == LeoFileNote.loadingMessage
        messageLabel.isHidden = isLoading
        loadingView.isHidden = !isLoading
        messageActions.show(note?.message == message ? note?.actions ?? [] : [])
        updateLoadingStrip()
        commentPath = path
        refreshComments(relayout: false)
    }

    private func hideMessage() {
        shownMessage = nil
        messageLabel.isHidden = true
        messageActions.isHidden = true
        loadingView.isHidden = true
    }

    /// The strip's progress follows the review's while the skeleton shows.
    private func updateLoadingStrip() {
        guard !loadingView.isHidden else { return }
        let host = model.dependencies.host
        loadingView.show(machine: host == .local ? nil : model.git.machineName, progress: model.loadProgress)
    }

    /// HEAD's and the index's texts, read again: origins follow a new HEAD, stage states a new index.
    func setGitTexts(head: String?, index: String?) {
        guard var content, content.headText != head || content.indexText != index else { return }
        content.headText = head
        content.indexText = index
        self.content = content
        // Origins and stage chips follow, and only they: the hunks can't change (the old side is the
        // same), so the diff is not worked out again and an edit's pending recompute is left alone.
        // Inline works out its own chips again; its text and layout stay.
        guard viewMode != .inline else { return inline.refreshOrigins() }
        guard let shownText else { return }
        rebuildHeaders(content: content, newText: shownText, keepingChips: true)
        positionHeaders()
    }

    /// Lets go of everything shown: the tab is closing.
    func close() async {
        loadTask?.cancel()
        let document = content?.heldDocument
        tearDownSides()
        content = nil
        if let document { await release(document, evenIfNoTabTookIt: true) }
    }

    /// Waits for the load, classifications and blame in flight.
    func settle() async {
        await loadTask?.value
        await actionTask?.value
        await recomputeTask?.value
        await keepEditsTask?.value
        await gitTextsTask?.value
        await origins?.settle()
        await symbolsTask?.value
    }

    private func releaseLater(_ document: LeoEditorDocument) {
        Task { await release(document, evenIfNoTabTookIt: false) }
    }

    private func keepEditsInATab(of document: LeoEditorDocument) {
        guard keptDocument != ObjectIdentifier(document), keepEditsTask == nil else { return }
        keepEditsTask = Task { [weak self, dependencies] in
            let kept = await dependencies.documents.keepEdits(document)
            guard let self else { return }
            if kept { keptDocument = ObjectIdentifier(document) }
            keepEditsTask = nil
        }
    }

    /// Lets go of the diff's hold on `document`. One with unsaved edits first goes to a background
    /// editor tab, so it shows as unsaved and the tab-close and quit prompts cover it: the diff is
    /// never the last holder of edits nobody saved. If no tab took it the hold is kept (a leak, not a
    /// loss) unless the view itself is closing, where the window's own teardown drops it.
    private func release(_ document: LeoEditorDocument, evenIfNoTabTookIt: Bool) async {
        if document.isDirty, await !dependencies.documents.keepEdits(document), !evenIfNoTabTookIt { return }
        await dependencies.documents.release(document)
    }

    // MARK: - Sides

    private func install(old: LeoDiffSide, new: LeoDiffSide) {
        oldSide = old
        newSide = new
        for container in [old.container, divider, new.container, headerLayer] {
            container.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(container)
        }
        NSLayoutConstraint.activate([
            old.container.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            old.container.topAnchor.constraint(equalTo: body.topAnchor),
            old.container.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: old.container.trailingAnchor),
            divider.topAnchor.constraint(equalTo: body.topAnchor),
            divider.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: metrics.dividerWidth),
            new.container.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            new.container.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            new.container.topAnchor.constraint(equalTo: body.topAnchor),
            new.container.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            old.container.widthAnchor.constraint(equalTo: new.container.widthAnchor),
            headerLayer.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            headerLayer.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            headerLayer.topAnchor.constraint(equalTo: body.topAnchor),
        ])
        let headerLayerBottom = headerLayer.bottomAnchor.constraint(equalTo: body.bottomAnchor)
        headerLayerBottom.isActive = true
        self.headerLayerBottom = headerLayerBottom
        for side in [old, new] {
            side.container.onGutterClick = { [weak self, weak side] point in
                guard let side, let line = side.line(atContainerPoint: point) else { return }
                self?.openComment(side: side.side == .old ? .old : .new, line: line + 1)
            }
            side.stack.onRevealHidden = { [weak self, side = side.side] request in self?.reveal(request.hidden, on: side) }
            // The region row across both sides is the button.
            side.stack.exposesPills = false
            side.stack.onOverlaysLaidOut = { [weak self] in
                self?.positionHeaders()
                self?.scrollSync?.scheduleLevel()
            }
        }
        scrollSync = LeoDiffScrollSync(
            old: old, new: new, layout: { [weak self] in self?.layout }, didScroll: { [weak self] in self?.positionHeaders() })
        applyViewMode()
        body.layoutSubtreeIfNeeded()
    }

    private func tearDownSides() {
        contentSubscriptions = []
        scrollSync = nil
        recomputeTask?.cancel()
        recomputeTask = nil
        needsRecompute = false
        gitTextsTask?.cancel()
        gitTextsTask = nil
        shownText = nil
        shownDiff = nil
        shownComputation = nil
        symbolsTask?.cancel()
        symbolsTask = nil
        origins?.cancel()
        origins = nil
        headerViews.forEach { $0.removeFromSuperview() }
        headerViews = []
        regionRows.forEach { $0.view.removeFromSuperview() }
        regionRows = []
        oldSide?.close()
        newSide?.close()
        oldSide = nil
        newSide = nil
        divider.removeFromSuperview()
        headerLayer.removeFromSuperview()
        inline.clear()
    }

    /// Re-applies on every diff refresh of this file, and when the document's
    /// text is replaced from disk (its projection collapsed with the edit).
    private func subscribe(to content: LeoDiffContent) {
        model.$changeSet.dropFirst().sink { [weak self] set in
            guard let self, let path, let shown = self.content else { return }
            // Another scope, or another tree, has other texts and another file to write: load them.
            guard set == nil || (model.effectiveScope == shown.scope && shown.isUnder(model.pathRoot)) else {
                Task { await self.load(path: path) }
                return
            }
            guard let set, let file = set.files.first(where: { $0.path == path }), file.state == .loaded else { return }
            let changed = file != self.content?.file
            self.content?.file = file
            // Every refresh publishes; only a change to this file's diff is worth a layout, and an
            // offscreen view waits to be shown (as for an edit) instead of working it out for nobody.
            if changed {
                if view.window == nil {
                    editGeneration += 1
                    recomputeTask?.cancel()
                    recomputeTask = nil
                    needsRecompute = true
                } else {
                    relayout(rebuildingHeaders: true)
                }
            }
            // A stage, an unstage or a commit since the load: Revert's state and origins follow.
            refreshGitTexts(in: set)
        }.store(in: &contentSubscriptions)
        newSide?.buffer.textEdits.sink { [weak self] _ in self?.textDidChange() }.store(in: &contentSubscriptions)
        // Published values arrive before they are stored: the hop reads the stored state.
        model.git.$isBusy.combineLatest(model.$isStale, model.$isConnected).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateEditability() }.store(in: &contentSubscriptions)
        model.git.$actionError.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.fileHeader.setNotice($0) }.store(in: &contentSubscriptions)
        // The index (or HEAD) may have moved: the same off-main refresh the review's own refresh runs.
        model.git.$indexRevision.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshGitTexts() }.store(in: &contentSubscriptions)
        // The value arrives before the model stores it: the rule reads the one passed.
        model.$hideWhitespace.dropFirst().sink { [weak self] in self?.updateEditability(hidesWhitespace: $0) }
            .store(in: &contentSubscriptions)
        guard let document = content.document else { return }
        document.$isDirty.sink { [weak self] in self?.fileHeader.setEdited($0) }.store(in: &contentSubscriptions)
        // Edits typed here must not live only in the diff: the unsaved gates (closing a tab, window
        // or row, quitting) look at editor tabs. The first edit puts the document in a background tab.
        document.$isDirty.filter { $0 }.sink { [weak self] _ in self?.keepEditsInATab(of: document) }
            .store(in: &contentSubscriptions)
        document.$isDirty.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateHeaderActions() }.store(in: &contentSubscriptions)
        document.$contentRevision.dropFirst().sink { [weak self] _ in self?.scheduleRelayout() }
            .store(in: &contentSubscriptions)
    }

    /// An edit (from any tab sharing the buffer) lays the file out again on
    /// the next main-loop turn: the revision moves just before the new text
    /// lands, and a burst of edits in one turn costs one layout. Headers are
    /// rebuilt (and origins worked out again) only when the hunks change.
    private func scheduleRelayout() {
        guard !isRelayoutScheduled else { return }
        isRelayoutScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isRelayoutScheduled = false
            relayout()
        }
    }

    // MARK: - Layout

    /// Lays the file out again from the texts as they are now, on the main
    /// actor (a load, a diff refresh, an option); a recompute in flight is
    /// older than this and is dropped.
    func relayout(rebuildingHeaders: Bool = false) {
        guard let input = diffInput() else { return }
        relayoutCount += 1
        editGeneration += 1
        recomputeTask?.cancel()
        recomputeTask = nil
        apply(LeoDiffComputation(input), from: input, rebuildingHeaders: rebuildingHeaders)
    }

    /// A snapshot of what the diff is worked out from.
    private func diffInput() -> LeoDiffInput? {
        guard let content, let old = oldSide, let new = newSide else { return nil }
        let options = LeoSideBySideLayout.Options(
            lineHeight: new.lineHeight, headerHeight: metrics.headerHeight, collapsesUnchanged: collapsesUnchanged,
            expanded: model.expandedRegions[content.file.path] ?? [], comments: commentGaps)
        return LeoDiffInput(
            gitHunks: content.file.diff.hunks, oldText: old.buffer.text, newText: new.buffer.text,
            hideWhitespace: model.hideWhitespace, options: options)
    }

    /// Shows a worked-out diff on both sides. Headers are rebuilt (and
    /// origins worked out again) only when the hunks change.
    private func apply(_ result: LeoDiffComputation, from input: LeoDiffInput, rebuildingHeaders: Bool = false) {
        guard let content, let old = oldSide, let new = newSide else { return }
        shownComputation = (input, result)
        // Inline, the side-by-side views stay as they were (hidden): switching back lays them out again.
        if viewMode == .inline {
            hunks = result.hunks
            layout = result.layout
            shownDiff = content.file.diff.replacingHunks(result.hunks)
            longestLines = result.longestLines
            showInline(input, hunks: result.hunks)
            return reconcileUnplacedComments(in: result.layout, asked: input.options.comments)
        }
        let hunksChanged = result.hunks != hunks
        hunks = result.hunks
        shownText = input.newText
        layout = result.layout
        shownDiff = content.file.diff.replacingHunks(result.hunks)
        old.show(result.layout.old, styles: result.layout.oldStyles, tokens: result.oldTokens)
        new.show(result.layout.new, styles: result.layout.newStyles, tokens: result.newTokens)
        if rebuildingHeaders || hunksChanged || headerViews.count != hunks.count {
            rebuildHeaders(content: content, newText: input.newText)
        }
        rebuildRegionRows(result.layout.regions.filter(\.isCollapsed))
        longestLines = result.longestLines
        sizeSides()
        positionHeaders()
        reconcileUnplacedComments(in: result.layout, asked: input.options.comments)
    }

    // MARK: - Recomputing after edits

    /// An edit in any view of the file: the diff is worked out again after a
    /// pause, off the main actor. Out of a window the view only notes it.
    private func textDidChange() {
        editGeneration += 1
        recomputeTask?.cancel()
        recomputeTask = nil
        guard view.window != nil else {
            needsRecompute = true
            return
        }
        let generation = editGeneration
        let sleep = dependencies.sleep
        recomputeTask = Task { [weak self] in
            do { try await sleep(Self.recomputeDelay) } catch { return }
            guard let self, !Task.isCancelled, generation == editGeneration else { return }
            await recompute(generation)
        }
    }

    /// Works the diff out from a snapshot and shows it, unless an edit (or a
    /// layout from the main actor) came after the snapshot.
    private func recompute(_ generation: Int) async {
        guard let input = diffInput() else { return }
        recomputeCount += 1
        let result = await dependencies.compute(input)
        guard generation == editGeneration else { return }
        apply(result, from: input)
    }

    /// Shown again after edits landed while hidden: worked out now.
    private func windowDidChange() {
        guard view.window != nil, needsRecompute else { return }
        needsRecompute = false
        let generation = editGeneration
        recomputeTask?.cancel()
        recomputeTask = Task { [weak self] in await self?.recompute(generation) }
    }

    private func rebuildRegionRows(_ regions: [LeoSideBySideLayout.Region]) {
        guard regions != regionRows.map(\.region) else { return }
        regionRows.forEach { $0.view.removeFromSuperview() }
        regionRows = regions.map { region in
            let row = LeoDiffRegionRowView(regionID: region.id, label: region.placeholder)
            row.onExpand = { [weak self] in self?.expandRegion(region.id) }
            row.scrollTarget = newSide?.scrollView
            row.isHidden = true
            headerLayer.addSubview(row)
            return (region, row)
        }
    }

    /// `keepingChips`: the hunks are the ones already shown (only the index or HEAD moved), so each
    /// header keeps its chip until the new one is worked out, instead of going blank.
    private func rebuildHeaders(content: LeoDiffContent, newText: String, keepingChips: Bool = false) {
        headerViews.forEach { $0.removeFromSuperview() }
        let kept = keepingChips ? origins?.chips : nil
        origins?.cancel()
        let origins = makeOrigins(for: hunks, content: content, newText: newText)
        if let kept { origins.seed(chips: kept) }
        origins.onChange = { [weak self] hunk in
            guard let self, headerViews.indices.contains(hunk) else { return }
            headerViews[hunk].setOrigin(self.origins?.chips[hunk])
            updateHeaderActions(hunk)
        }
        self.origins = origins
        headerViews = hunks.enumerated().map { index, hunk in
            let header = LeoDiffHunkHeaderView(hunk: hunk)
            header.scrollTarget = newSide?.scrollView
            header.isHidden = true
            header.onAction = { [weak self] in self?.perform($0, hunk: index) }
            headerLayer.addSubview(header)
            return header
        }
        for (hunk, chip) in origins.chips where headerViews.indices.contains(hunk) { headerViews[hunk].setOrigin(chip) }
        updateHeaderActions()
        refreshSymbols()
    }

    private func currentOrigins(for hunks: [LeoHunk]) -> LeoDiffOrigins? {
        guard let content, let new = newSide else { return nil }
        return makeOrigins(for: hunks, content: content, newText: new.buffer.text)
    }

    private func makeOrigins(for hunks: [LeoHunk], content: LeoDiffContent, newText: String) -> LeoDiffOrigins {
        let path = content.file.path
        let texts = dependencies.texts()
        return LeoDiffOrigins(mode: LeoDiffOrigins.mode(for: content, newText: newText), hunks: hunks, blames: blames) { lines in
            try await texts?.newestCommit(path: path, lines: lines)
        }
    }

    /// Names each header's declaration from the grammar, once both sides have parsed.
    private func refreshSymbols() {
        symbolsTask?.cancel()
        guard let old = oldSide, let new = newSide else { return }
        let hunks = hunks
        symbolsTask = Task { [weak self] in
            let symbols = await LeoDiffSymbols.symbolsSettled(for: hunks, old: old.buffer, new: new.buffer)
            guard !Task.isCancelled, let symbols, let self, self.hunks == hunks else { return }
            for (header, symbol) in zip(headerViews, symbols) {
                if let symbol { header.setSymbol(symbol) } else { header.useGitSymbol() }
            }
        }
    }

    /// One document size for both sides: as tall as the taller side's layout
    /// (plus room for a trailing empty line) and as wide as the wider side's
    /// longest line, at least filling each viewport. The two then scroll the
    /// same distance on both axes, and show the same scrollers.
    private func sizeSides() {
        guard let layout, let old = oldSide, let new = newSide else { return }
        let gap0 = max(layout.old.gapHeight(beforeLine: 0), layout.new.gapHeight(beforeLine: 0))
        let inset = old.textView.baseTextContainerInset.height
        let content = max(layout.height(.old), layout.height(.new)) + gap0 + 2 * inset + 2 * new.lineHeight
        let viewport = NSSize(
            width: max(old.scrollView.contentSize.width, new.scrollView.contentSize.width),
            height: max(old.scrollView.contentSize.height, new.scrollView.contentSize.height))
        let width = max(old.contentWidth(forLongestLine: longestLines.old), new.contentWidth(forLongestLine: longestLines.new))
        let document = NSSize(width: max(width, viewport.width), height: max(content, viewport.height))
        old.size(document: document)
        new.size(document: document)
        insetHeaderLayer()
    }

    /// Stops the header layer above the horizontal scrollers (whose row the
    /// document size just decided), so no header or Show row draws over one.
    private func insetHeaderLayer() {
        let inset = [oldSide, newSide].compactMap { $0?.horizontalScrollerHeight }.max() ?? 0
        if let headerLayerBottom, headerLayerBottom.constant != -inset { headerLayerBottom.constant = -inset }
    }

    /// Frames each hunk header over its gap (from the new side, or the old
    /// side where the new one has no line there); a header coming into view
    /// has its origin worked out.
    private func positionHeaders() {
        guard viewMode == .sideBySide, let old = oldSide, let new = newSide else { return }
        positionRegionRows(old: old, new: new)
        positionComments(old: old, new: new)
        guard !headerViews.isEmpty else { return }
        let newFrames = new.gapFrames(in: headerLayer)
        let oldFrames = old.gapFrames(in: headerLayer)
        let bounds = headerLayer.bounds
        for (index, header) in headerViews.enumerated() {
            let id = LeoSideBySideLayout.headerGapID(index)
            guard let gap = newFrames[id] ?? oldFrames[id] else {
                header.isHidden = true
                continue
            }
            let frame = NSRect(x: 0, y: gap.minY, width: bounds.width, height: gap.height)
            if header.frame != frame { header.frame = frame }
            header.isHidden = false
            if frame.intersects(bounds) { origins?.headerBecameVisible(index) }
        }
    }

    /// Frames each region row over its placeholder row (the new side's, or
    /// the old side's when only that one is in view), across the whole diff.
    private func positionRegionRows(old: LeoDiffSide, new: LeoDiffSide) {
        let width = headerLayer.bounds.width
        for (region, row) in regionRows {
            guard let placeholder = new.rowFrame(ofLine: region.new.lowerBound, in: headerLayer)
                ?? old.rowFrame(ofLine: region.old.lowerBound, in: headerLayer) else {
                row.isHidden = true
                continue
            }
            let frame = NSRect(x: 0, y: placeholder.minY, width: width, height: placeholder.height)
            if row.frame != frame { row.frame = frame }
            row.isHidden = false
        }
    }

    // MARK: - Regions and comments

    /// Expands an unchanged region in place on both sides.
    func expandRegion(_ id: Int) {
        guard let path else { return }
        guard model.expandedRegions[path]?.contains(id) != true else { return }
        model.expandedRegions[path, default: []].insert(id)
        relayout()
    }

    /// The user reached a placeholder row on one side: its region opens on both.
    private func reveal(_ hidden: LeoTextProjection.HiddenRange, on side: LeoSideBySideLayout.Side) {
        guard let region = layout?.regions.first(where: { (side == .old ? $0.old : $0.new) == hidden.lines }) else { return }
        expandRegion(region.id)
    }

    /// The comment boxes' heights below their lines; both sides open the room.
    func setCommentGaps(_ comments: [LeoSideBySideLayout.Comment], relayout shouldRelayout: Bool = true) {
        guard comments != commentGaps else { return }
        commentGaps = comments
        guard shouldRelayout else { return }
        // Heights alone (a resize wraps the cards again): the diff on screen is still right, so only
        // the room for the boxes is rebuilt.
        guard let shownComputation, let input = diffInput(), shownComputation.input.differsOnlyInGaps(from: input) else {
            return relayout()
        }
        editGeneration += 1
        recomputeTask?.cancel()
        recomputeTask = nil
        apply(shownComputation.result.replacingGaps(in: input), from: input)
    }

    // MARK: - Comments

    private var commentActions: LeoCommentOverlays.Actions {
        LeoCommentOverlays.Actions(
            setText: { [weak self] in self?.model.setComposerText($0, $1) },
            cancel: { [weak self] in self?.closeComment($0) },
            submit: { [weak self] in self?.model.submitComposer($0) },
            edit: { [weak self] in self?.model.editComposer(for: $0) },
            delete: { [weak self] in self?.model.removeComment($0) })
    }

    /// Esc or Cancel on a box: it closes, after asking when that would lose words.
    private func closeComment(_ id: UUID) {
        guard model.composerNeedsDiscardConfirmation(id) else { return model.cancelComposer(id) }
        guard !isAskingToDiscard else { return }
        isAskingToDiscard = true
        Task { [weak self, confirm = dependencies.confirmDiscardComment] in
            let discard = await confirm(self?.view.window)
            guard let self else { return }
            isAskingToDiscard = false
            if discard { model.cancelComposer(id) }
        }
    }

    private func makeInlineCommentOverlays(parent: NSView) -> LeoCommentOverlays {
        LeoCommentOverlays(parent: parent, strip: NSStackView(), agent: { [weak self] in self?.model.session.agent ?? "" }, actions: commentActions)
    }

    /// The width a card wraps to: one side's half, or the whole body inline.
    private func commentWidthEstimate() -> CGFloat {
        let width = isViewLoaded && body.bounds.width > 0 ? body.bounds.width : 640
        return max(viewMode == .inline ? width : (width - metrics.dividerWidth) / 2, 200)
    }

    /// Brings the comment views and the room opened for them up to what the model holds for this file.
    func refreshComments(relayout shouldRelayout: Bool = true) {
        guard isViewLoaded else { return }
        let all = resolvedCommentItems()
        // Every placed one asks for a gap; the ones the layout then can't give go to the outdated strip.
        let unplaced = all.placed.filter { unplacedComments.contains($0.id) }
        let items = LeoCommentItems(
            placed: all.placed.filter { !unplacedComments.contains($0.id) }, outdated: all.outdated + unplaced.map(\.outdated))
        commentItems = items
        // Only the mode in view has comment views (the other has none to take the caret). The strip of
        // outdated ones belongs to this view in both modes.
        let focusing = model.takeFocusRequest()
        if viewMode == .inline {
            commentOverlays.update(LeoCommentItems(placed: [], outdated: items.outdated), focusing: focusing)
            inline.setComments(LeoCommentItems(placed: items.placed, outdated: []), focusing: focusing)
        } else {
            commentOverlays.update(items, focusing: focusing)
        }
        outdatedStripHeight.isActive = items.outdated.isEmpty
        commentWidth = commentWidthEstimate()
        let width = commentWidth
        setCommentGaps(
            all.placed.map { item in
                LeoSideBySideLayout.Comment(
                    id: item.id.uuidString, side: item.side == .old ? .old : .new, line: item.line - 1,
                    height: LeoCommentOverlays.gapHeight(for: item, width: width))
            }, relayout: shouldRelayout)
        if let old = oldSide, let new = newSide { positionComments(old: old, new: new) }
    }

    /// The file's comments, each found at its line in the diff as shown.
    private func resolvedCommentItems() -> LeoCommentItems {
        (commentPath.map { model.commentItems(for: $0) } ?? LeoCommentItems()).resolved(in: shownDiff)
    }

    /// After a layout: which comments it had no row for. A change in that set moves them to or from
    /// the outdated strip.
    private func reconcileUnplacedComments(in layout: LeoSideBySideLayout, asked: [LeoSideBySideLayout.Comment]) {
        let placed = Set((layout.old.gaps + layout.new.gaps).map(\.id))
        let missing = Set(asked.filter { !placed.contains(LeoSideBySideLayout.commentGapID($0.id)) }.compactMap { UUID(uuidString: $0.id) })
        // The lines comments are found at come from this diff, so the gaps asked for may be out of date.
        let wanted = Dictionary(
            resolvedCommentItems().placed.map { ($0.id.uuidString, $0.line - 1) }, uniquingKeysWith: { first, _ in first })
        let askedLines = Dictionary(asked.map { ($0.id, $0.line) }, uniquingKeysWith: { first, _ in first })
        let isAsked = wanted.allSatisfy { askedLines[$0.key] == $0.value }
        guard missing != unplacedComments || !isAsked else { return }
        unplacedComments = missing
        // The gaps follow the moved lines (a change relays out once).
        refreshComments()
    }

    /// Frames each box over its gap, on the half of the side it is on.
    private func positionComments(old: LeoDiffSide, new: LeoDiffSide) {
        guard viewMode == .sideBySide else { return }
        let gaps = (old: old.gapFrames(in: headerLayer), new: new.gapFrames(in: headerLayer))
        let containers = (old: old.commentContainer(in: headerLayer), new: new.commentContainer(in: headerLayer))
        let sides = Dictionary(commentItems.placed.map { ($0.id, $0.side) }, uniquingKeysWith: { first, _ in first })
        commentOverlays.position { id in
            guard let side = sides[id] else { return nil }
            let isOld = side == .old
            guard let gap = (isOld ? gaps.old : gaps.new)[LeoSideBySideLayout.commentGapID(id.uuidString)] else { return nil }
            return LeoCommentOverlays.boxFrame(gap: gap, container: isOld ? containers.old : containers.new)
        }
    }

    /// A box below `line` (1-based) of `side`; a line the diff doesn't show can't be commented on.
    func openComment(side: LeoReviewComment.Side, line: Int) {
        // Lines are numbered as the buffer has them, which git's numbering matches only once it is saved.
        guard LeoHunkActions.commentReason(isBufferDirty: content?.document?.isDirty == true) == nil else { return NSSound.beep() }
        guard let path, model.openComposer(path: path, side: side, line: line) != nil else { return NSSound.beep() }
    }

    /// The Comment on a hunk's header: a box below the hunk's last changed line.
    private func commentOnHunk(_ index: Int) {
        guard hunks.indices.contains(index) else { return }
        let lines = hunks[index].lines
        if let added = lines.last(where: { $0.kind == .added })?.newNumber { return openComment(side: .new, line: added) }
        if let removed = lines.last(where: { $0.kind == .removed })?.oldNumber { openComment(side: .old, line: removed) }
    }

    // MARK: - Inline view

    /// Switches between the side-by-side and inline views, keeping the hunk
    /// at the top of the view where it was.
    func setViewMode(_ mode: ViewMode) {
        fileHeader.setMode(mode == .inline ? 1 : 0)
        guard mode != viewMode else { return }
        let keep = (visibleTop ?? 0) > 0 ? currentHunk : nil
        // A box with the caret is replaced by the other mode's: the caret follows.
        if let focused = commentOverlays.focusedBoxID ?? inline.focusedCommentBoxID { model.focusRequest = focused }
        viewMode = mode
        applyViewMode()
        refreshComments(relayout: false)
        // Coming back, the side-by-side views catch up with every edit made meanwhile.
        relayout(rebuildingHeaders: mode == .sideBySide)
        view.layoutSubtreeIfNeeded()
        if let keep { showHunk(keep) }
    }

    /// The hunk whose header is at or above the top of the shown view.
    var currentHunk: Int? {
        if viewMode == .inline { return inline.currentHunk }
        guard !hunks.isEmpty else { return nil }
        // Measured, not estimated: the header's real place below the top of the view.
        return (0..<hunks.count).last { index in
            guard let (side, line) = anchorSide(of: index), let offset = side.offsetFromTop(ofLine: line) else { return false }
            return offset - metrics.headerHeight <= LeoInlineDiffViewController.currentHunkSlack
        } ?? 0
    }

    private func applyViewMode() {
        let isInline = viewMode == .inline
        inline.view.isHidden = !isInline
        for view in [oldSide?.container, divider, newSide?.container, headerLayer] as [NSView?] { view?.isHidden = isInline }
        if !isInline { inline.clear() }
    }

    private func showInline(_ input: LeoDiffInput, hunks: [LeoHunk]) {
        guard let content, let old = oldSide, let new = newSide else { return }
        inline.show(LeoInlineDiffViewController.Input(
            path: content.file.path, hunks: hunks, oldText: input.oldText, newText: input.newText, options: input.options,
            oldBuffer: old.buffer, newBuffer: new.buffer))
    }

    // MARK: - Hunk navigation

    func showNextHunk() {
        if viewMode == .inline { return inline.showNextHunk() }
        guard let top = visibleTop else { return }
        if let next = (0..<hunks.count).first(where: { estimatedHeaderTop($0) > top + 1 }) { showHunk(next) }
    }

    func showPreviousHunk() {
        if viewMode == .inline { return inline.showPreviousHunk() }
        guard let top = visibleTop else { return }
        if let previous = (0..<hunks.count).last(where: { estimatedHeaderTop($0) < top - 1 }) { showHunk(previous) }
    }

    /// Scrolls hunk `index`'s header to the top: its first line is laid out
    /// and scrolled to, a few rounds, as TextKit corrects the heights it
    /// estimated above it; the other side is then levelled against it.
    func showHunk(_ index: Int) {
        if viewMode == .inline { return inline.showHunk(index) }
        guard let layout, layout.hunkAnchors.indices.contains(index), let (side, line) = anchorSide(of: index) else { return }
        let clip = side.scrollView.contentView
        for _ in 0..<LeoEditorViewStack.maxAnchorRounds {
            guard let textTop = side.textTop(ofLine: line) else { return }
            let target = clip.constrainBoundsRect(NSRect(origin: NSPoint(x: clip.bounds.minX, y: textTop - metrics.headerHeight), size: clip.bounds.size)).origin
            if abs(clip.bounds.minY - target.y) <= LeoEditorViewStack.anchorTolerance { break }
            clip.scroll(to: target)
            side.scrollView.reflectScrolledClipView(clip)
            side.textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        }
        scrollSync?.level(from: side)
        positionHeaders()
    }

    /// The side and line a hunk's header sits above: the new side's, unless
    /// the hunk starts past its last line.
    private func anchorSide(of index: Int) -> (LeoDiffSide, Int)? {
        guard let layout, let old = oldSide, let new = newSide else { return nil }
        let anchor = layout.hunkAnchors[index]
        if anchor.new < LeoSideBySideLayout.gitLineCount(of: new.buffer.text) { return (new, anchor.new) }
        if anchor.old < LeoSideBySideLayout.gitLineCount(of: old.buffer.text) { return (old, anchor.old) }
        return nil
    }

    private var visibleTop: CGFloat? {
        (viewMode == .inline ? inline.side : newSide)?.scrollView.contentView.bounds.minY
    }

    /// Where hunk `index`'s header is, from the layout (choosing which hunk
    /// is next; the scroll itself uses real layout).
    private func estimatedHeaderTop(_ index: Int) -> CGFloat {
        guard let layout, let (side, line) = anchorSide(of: index) else { return .greatestFiniteMagnitude }
        let projection = layout.projection(side.side)
        let gaps = projection.gaps(in: 0..<(line + 1)).reduce(0) { $0 + $1.height }
        return side.textView.baseTextContainerInset.height + CGFloat(projection.displayRow(forLine: line)) * side.lineHeight + gaps - metrics.headerHeight
    }

    func hunkHeaderView(at index: Int) -> LeoDiffHunkHeaderView? {
        headerViews.indices.contains(index) ? headerViews[index] : nil
    }

    // MARK: - Hunk actions

    /// Each header's actions as `LeoHunkActions` decides from what is known now; one header
    /// (a chip just changed) or all.
    func updateHeaderActions(_ only: Int? = nil, hidesWhitespace: Bool? = nil) {
        guard let content else { return }
        let indices = only.map { [$0] } ?? Array(headerViews.indices)
        for index in indices where headerViews.indices.contains(index) {
            headerViews[index].setActions(
                actionItems(for: index, content: content, hidesWhitespace: hidesWhitespace), isBusy: model.git.isBusy)
        }
    }

    /// What hunk `index`'s header offers: `LeoHunkActions` is the one table (Revert, Stage, Unstage
    /// and Comment, and why one is disabled). `hidesWhitespace` overrides the model's while its
    /// change is still being published.
    func actionItems(for index: Int, content: LeoDiffContent, hidesWhitespace: Bool? = nil) -> [LeoHunkActionItem] {
        let context = LeoHunkActionContext(
            kind: origins?.actionKind(of: index, scope: content.scope) ?? LeoDiffOrigins.unknownKind(content.scope),
            offlineMachine: model.isOffline ? model.git.machineName : nil,
            isLossyPath: LeoDiffLoader.isLossy(content.file),
            isBufferDirty: content.document?.isDirty == true, hidesWhitespace: hidesWhitespace ?? model.hideWhitespace,
            hasWorkingFile: content.heldDocument != nil, isInline: viewMode == .inline,
            isStageStateUnavailable: content.scope == .uncommitted && content.indexText == nil)
        return LeoHunkActions.actions(for: context)
    }

    /// A header's Revert, Stage, Unstage or Comment, on the hunk as shown. Stage and Unstage go through
    /// the model, Revert through `revertHunk`; each re-reads git and refuses (through
    /// `LeoHunkGuard`) a hunk the file moved out from. The action's state is checked again first.
    func perform(_ action: LeoHunkAction, hunk index: Int) {
        guard let content, hunks.indices.contains(index),
            actionItems(for: index, content: content).first(where: { $0.action == action })?.isEnabled == true
        else { return }
        if action == .comment { return commentOnHunk(index) }
        guard actionTask == nil else { return }
        let hunk = hunks[index]
        let path = content.file.path
        actionTask = Task { [weak self] in
            defer { self?.actionTask = nil }
            guard let self else { return }
            switch action {
            case .stage: await model.git.stageHunk(hunk, path: path)
            case .unstage: await model.git.unstageHunk(hunk, path: path)
            case .revert: await revertHunk(at: index)
            case .comment: break
            }
        }
    }

    /// The header for hunk `index`'s write actions while it isn't known yet.
    func hunkActionState(_ action: LeoHunkAction, hunk index: Int) -> (isEnabled: Bool, reason: String?)? {
        hunkHeaderView(at: index)?.actionState(action)
    }

    var noticeText: String? { fileHeader.noticeText }

    /// ⌘S reaches the diff only while it shows a working file; otherwise it
    /// goes on to the window's editor.
    override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(saveDocument(_:)) { return content?.document != nil }
        return super.responds(to: selector)
    }

    // MARK: - File actions

    private func toggleViewed() {
        guard let path else { return }
        model.toggleViewed(path)
        fileHeader.setViewed(model.isViewed(path))
    }

    private func openInEditor() {
        guard let path else { return }
        dependencies.openInEditor(path, layout?.hunkAnchors.first.map { $0.new + 1 })
    }
}

/// Intra-line changes for a diff's changed pairs, and line measures.
enum LeoDiffTokens {
    /// Past this share of a line's words changed, the pair gets no intra-line highlights.
    static let maxChangedShare = 0.5

    private static func withoutCR(_ line: String) -> String {
        line.utf16.last == 0x0D ? String(line.utf16.dropLast()) ?? line : line
    }

    /// Each changed pair's differing characters, by line, per side.
    static func tokens(for pairs: [LeoSideBySideLayout.Pair], old: String, new: String) -> (old: [Int: LeoDiffLineTokens], new: [Int: LeoDiffLineTokens]) {
        let changed = pairs.filter(\.isChange)
        guard !changed.isEmpty else { return ([:], [:]) }
        let oldLines = old.components(separatedBy: "\n")
        let newLines = new.components(separatedBy: "\n")
        var result: (old: [Int: LeoDiffLineTokens], new: [Int: LeoDiffLineTokens]) = ([:], [:])
        for pair in changed where oldLines.indices.contains(pair.old) && newLines.indices.contains(pair.new) {
            // A CRLF line keeps its "\r" after the split; the highlight is for the text before it.
            let (oldText, newText) = (withoutCR(oldLines[pair.old]), withoutCR(newLines[pair.new]))
            let ranges = LeoLineDiff.tokenChanges(from: oldText, to: newText, maxChangedShare: maxChangedShare)
            if !ranges.old.isEmpty { result.old[pair.old] = LeoDiffLineTokens(text: oldText, ranges: ranges.old) }
            if !ranges.new.isEmpty { result.new[pair.new] = LeoDiffLineTokens(text: newText, ranges: ranges.new) }
        }
        return result
    }

    /// The longest line's length in UTF-16 units.
    static func longestLine(_ text: String) -> Int {
        var longest = 0
        var current = 0
        for unit in text.utf16 {
            if unit == 0x0A {
                longest = max(longest, current)
                current = 0
            } else {
                current += 1
            }
        }
        return max(longest, current)
    }
}

/// The diff view's root: tells the controller when it joins or leaves a
/// window (a hidden tab's view is out of one).
final class LeoDiffRootView: NSView {
    var onWindowChange: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?()
    }
}
