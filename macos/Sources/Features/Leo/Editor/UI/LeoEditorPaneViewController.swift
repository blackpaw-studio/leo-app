import AppKit
import Combine
import LeoKit

/// One editor tab's view (B-273): header, inline banner, and content --
/// the text view, or (B-278) rendered Markdown or a media/document preview
/// (`LeoEditorContentHostView`) -- bound to a `LeoEditorPaneModel`. It checks the disk whenever its window
/// becomes key (or it's shown again), and closes on ⌘W while it has
/// focus. It never takes focus by itself -- not on a new document, not on
/// a reveal -- so a file opened in the background leaves focus where it
/// is; `LeoEditorTabsViewController` focuses it when the user asks. One
/// per tab, so undo, scroll and selection survive switching tabs.
final class LeoEditorPaneViewController: NSViewController {
    /// The narrowest a pane in the strip gets: the docks' 200 pt stop (B-439).
    static let minimumWidth: CGFloat = LeoPaneDockMetrics.minimumSize

    let model: LeoEditorPaneModel
    /// How far below the pane's top edge its header row starts, centred on
    /// the sidebar header's line under the toolbar; nil keeps the header's
    /// own row. See `LeoTitlebarInsets`.
    private let headerTopInset: LeoToolbarInset?
    private let header = LeoEditorHeaderView()
    private let separator = NSBox()
    let banner = LeoEditorBannerView()
    let contentHost: LeoEditorContentHostView
    let textView: LeoEditorTextView
    /// This tab's Rendered/Raw choice (B-278); never saved.
    var presentation = LeoEditorPresentation()
    private var previewSubscription: AnyCancellable?
    private weak var shownPreview: LeoFilePreview?
    /// The preview state as last published (`@Published` sends it before
    /// the property changes).
    private var previewState: LeoFilePreview.State?
    private var modelSubscriptions: Set<AnyCancellable> = []
    private var documentSubscriptions: Set<AnyCancellable> = []
    var changeBarsSubscription: AnyCancellable?
    var shownDocumentID: LeoEditorFileID? { shownDocument?.fileID }
    let jumpBar = LeoJumpBarView()
    let statusBar = LeoEditorStatusBar()
    var statusTask: Task<Void, Never>?
    var branchTask: Task<Void, Never>?
    var outlineTask: Task<Void, Never>?
    var statusDetails = LeoPaneStatusDetails()
    /// The file `statusDetails` was read for.
    var statusFile: LeoEditorFileID?
    var outlinePopover: NSPopover?
    var symbolsObserver: NSObjectProtocol?
    var shownDirty = false
    private var keyWindowObserver: NSObjectProtocol?
    private weak var shownDocument: LeoEditorDocument?
    private var shownRevision = 0
    private var appliedReveal: UUID?
    /// The scroll the first preview of a run found, for Esc to restore.
    var previewStart: LeoEditorTextView.ScrollPosition?
    /// The files the header's pop-up offers; the model's own by default.
    var recents: () -> [LeoEditorFileID]
    /// Opens a file the header's pop-up offers.
    var onSelectRecent: ((LeoEditorFileID) -> Void)?
    /// Closes this tab (the header's button, ⌘W); closes the document by default.
    var onCloseRequest: (() -> Void)?
    /// The row's agent, as the reload notice and annotation name it; nil on
    /// a row that isn't an agent's.
    var agentName: () -> String? = { nil }
    /// What the last banner action's outcome says under the banner (a
    /// failure, a further conflict, a save waiting on the machine).
    var bannerNote: String?
    /// Compare… (06c): the banner shows its button once this is set and
    /// the conflict has the agent's text to merge.
    var onCompare: (() -> Void)?
    /// "Kept your version" with Show Agent's Version, after Keep Mine.
    let keepMineNotice = LeoKeepMineNoticeView()
    /// "Reloaded · …" over the text while a reload's notice is up (06a).
    let reloadNotice = LeoReloadNoticeView()
    /// Show Change's diff over the text, until Close.
    var textPair: LeoTextPairDiffViewController?
    /// The resolve view (06c) over the tab, until it exits.
    var merge: LeoMergeViewController?
    /// How this tab shows its document's clean reloads.
    private(set) lazy var reloadPresenter = makeReloadPresenter()
    /// This tab's text took focus.
    var onFocus: (() -> Void)? {
        get { textView.onBecomeFirstResponder }
        set { textView.onBecomeFirstResponder = newValue }
    }

    /// Binds to the model right away: a collapsed split item's view isn't
    /// loaded until it is shown, so binding in `loadView` would never show it.
    init(model: LeoEditorPaneModel, headerTopInset: LeoToolbarInset? = nil) {
        self.model = model
        self.headerTopInset = headerTopInset
        let (scrollView, textView) = LeoEditorTextView.make()
        self.textView = textView
        contentHost = LeoEditorContentHostView(textScrollView: scrollView, textView: textView)
        recents = { [weak model] in model?.recents ?? [] }
        super.init(nibName: nil, bundle: nil)
        textView.delegate = self
        // Several carets in editor tabs only (M2 plan decision 6).
        textView.isMultiCursorEnabled = true
        textView.multiCursor?.onCursorCountChange = { [weak self] in self?.updateStatus() }
        LeoFoldController.install(on: textView)
        header.onSelectRecent = { [weak self] fileID in self?.openRecent(fileID) }
        header.onClose = { [weak self] in self?.closePane() }
        header.onToggleRaw = { [weak self] in self?.toggleRawPresentation() }
        header.onToggleZoom = { [weak self] in self?.toggleImageZoom() }
        contentHost.onZoomChange = { [weak self] in self?.refreshChrome() }
        jumpBar.onOpenOutline = { [weak self] anchor in self?.openOutline(from: anchor) }
        contentHost.onUnavailableAction = { [weak self] action in self?.perform(action) }
        banner.onAction = { [weak self] action in self?.perform(action) }
        model.onSaveBlocked = { [weak self] in self?.flashBanner() }
        bindModel()
        observeKeyWindow()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let keyWindowObserver { NotificationCenter.default.removeObserver(keyWindowObserver) }
        if let symbolsObserver { NotificationCenter.default.removeObserver(symbolsObserver) }
    }

    override func loadView() {
        separator.boxType = .separator
        let rows = [header, separator, jumpBar, banner, contentHost, statusBar]
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .width
        stack.setHuggingPriority(.defaultLow, for: .vertical)
        stack.setAccessibilityLabel("Editor pane")
        // `.width` alignment alone leaves a row as narrow as its content:
        // the banner then sat at the trailing edge (B-045). Every row spans
        // the pane.
        NSLayoutConstraint.activate(rows.map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor) })
        if let headerTopInset {
            LeoTitlebarInsets.insetHeader(of: stack, inset: headerTopInset, centring: header.closeControl).store(in: &modelSubscriptions)
        }
        view = stack
        installReloadNotice(in: stack)
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumWidth).isActive = true
    }

    /// Puts the pane's tab strip (B-273) under this tab's header. One strip
    /// serves every tab: it moves to the tab on screen.
    func install(tabBar: NSView) {
        guard let stack = view as? NSStackView, tabBar.superview !== stack,
              let index = stack.arrangedSubviews.firstIndex(of: separator) else { return }
        tabBar.removeFromSuperview()
        stack.insertArrangedSubview(tabBar, at: index + 1)
        tabBar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    // MARK: - Actions (responder chain, while focus is in the pane)

    /// ⌘W with focus in the pane closes the tab, not the terminal.
    @objc func close(_ sender: Any?) {
        closePane()
    }

    /// A pane just shown may join its window only on the next layout, so
    /// a focus request that can't land yet is retried once, next turn.
    func focusText() {
        if let merge { return merge.focusResult() }
        if let window = view.window, window.makeFirstResponder(contentHost.focusTarget) { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = view.window else { return }
            window.makeFirstResponder(contentHost.focusTarget)
        }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        textView.fillVisibleHeight()
    }

    var hasFocus: Bool {
        guard let responder = view.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: view)
    }

    // MARK: - Binding

    private func bindModel() {
        model.$document
            .receive(on: DispatchQueue.main)
            .sink { [weak self] document in self?.show(document) }
            .store(in: &modelSubscriptions)
        model.$recents
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshChrome() }
            .store(in: &modelSubscriptions)
        model.$reveal
            .receive(on: DispatchQueue.main)
            .sink { [weak self] reveal in self?.apply(reveal) }
            .store(in: &modelSubscriptions)
        model.compareRequests
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.onCompare?() }
            .store(in: &modelSubscriptions)
        model.mergeChoiceRequests
            .receive(on: DispatchQueue.main)
            .sink { [weak self] side in self?.merge?.chooseFirstUnresolved(side) }
            .store(in: &modelSubscriptions)
        model.previewRequests
            .receive(on: DispatchQueue.main)
            .sink { [weak self] request in self?.applyPreview(request) }
            .store(in: &modelSubscriptions)
        model.$replacePreview.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshChrome() }
            .store(in: &modelSubscriptions)
        // An edit clears the struck matches (`LeoEditorDecorations`), and the banner counting them goes too.
        _ = textView.editObserver.observe { [weak model] _ in model?.showReplacePreview(nil) }
        // A close waiting on the document says so (a pending quit offers to
        // quit anyway), and locks the text once it's decided.
        model.$leaveAnyway.map { _ in () }
            .merge(with: model.$isWaitingToClose.map { _ in () }, model.$isOfferShowing.map { _ in () }, model.$isCommittedToClose.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refreshChrome() }
            .store(in: &modelSubscriptions)
    }

    private func show(_ document: LeoEditorDocument?) {
        documentSubscriptions.removeAll()
        guard let document else {
            shownDocument = nil
            reloadPresenter.bind(nil)
            closeMerge()
            closeTextPair()
            resetConflictPresentation()
            // Let go of the old buffer (its document is closing).
            textView.show(LeoEditorBuffer())
            previewStart = nil
            unbindChangeBars()
            refreshStatus(for: nil)
            observePreview(of: nil)
            // Its preview may delete its folder any moment now.
            contentHost.clear()
            refreshChrome()
            return
        }
        if document !== shownDocument {
            shownDocument = document
            shownRevision = document.contentRevision
            textView.isEditable = isEditable(document)
            // The document's buffer, shared with any other view of it: its
            // text, undo and colours come along.
            textView.show(document.buffer)
            reloadPresenter.bind(document)
            closeMerge()
            closeTextPair()
            resetConflictPresentation()
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollToBeginningOfDocument(nil)
            textView.assertTextKit2()
            presentation = LeoEditorPresentation()
            observePreview(of: document)
            bindChangeBars(for: document)
            appliedReveal = nil
            // A preview of the old file ends with it (the view cleared its band).
            previewStart = nil
            apply(model.reveal)
            refreshContent(rerender: true)
            refreshStatus(for: document)
        }
        // Chrome follows every published change (the next run-loop turn,
        // after the value has landed).
        document.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.documentChanged() }
            .store(in: &documentSubscriptions)
        refreshChrome()
    }

    private func documentChanged() {
        guard let document = shownDocument else { return }
        if document.preview !== shownPreview {
            observePreview(of: document)
            refreshContent()
        }
        trimConflictPresentation(for: document)
        let textReplaced = document.contentRevision != shownRevision
        updateChangeBars(for: document, textReplaced: textReplaced)
        if textReplaced {
            shownRevision = document.contentRevision
            // The buffer took the new text (once, for every view); each view
            // keeps its own caret, inside it.
            textView.isEditable = isEditable(document)
            textView.clampSelection()
            refreshContent(rerender: true)
            refreshStatus(for: document)
        } else if !document.isPreview {
            // A save going pending (or landing on reconnect) changes the machine text.
            updateStatus()
        }
        refreshChrome()
    }

    func refreshChrome() {
        header.update(document: model.document, recents: recents())
        header.update(presentation: headerPresentation)
        banner.show(shownBanner)
        if let document = shownDocument { textView.isEditable = isEditable(document) }
    }

    /// Read-only once a close is decided (its prompt answered, or none
    /// needed) and waits on the document: nothing typed then would be
    /// kept, or a save queued behind it would write it after Don't Save.
    /// Still editable while the close merely waits its turn.
    private func isEditable(_ document: LeoEditorDocument) -> Bool {
        !document.isReadOnly && !model.isCommittedToClose
    }

    /// The banner for the model as it is now.
    /// None while the resolve view is up: its header takes the banner's place.
    var shownBanner: LeoEditorBanner? {
        guard merge == nil else { return nil }
        return LeoEditorBanner.current(
            for: model.document, isQuitWaiting: model.leaveAnyway != nil && model.isWaitingToClose, canLeave: !model.isOfferShowing,
            isWaitingToClose: model.isWaitingToClose, label: agentEditLabel, canCompare: onCompare != nil && agentName() != nil && canCompare, note: bannerNote,
            replacePreview: model.replacePreview
        )
    }

    private func apply(_ reveal: LeoEditorReveal?) {
        guard let reveal, reveal.id != appliedReveal, reveal.fileID == shownDocument?.fileID else { return }
        appliedReveal = reveal.id
        // The line is in the source (B-278).
        if !presentation.isRaw {
            presentation = presentation.revealing()
            refreshContent()
        }
        textView.reveal(line: reveal.line, column: reveal.column)
    }

    /// Follows the document's preview state as it's published -- at once,
    /// so a Quick Look view or movie lets go of its file before the
    /// preview deletes its folder.
    private func observePreview(of document: LeoEditorDocument?) {
        shownPreview = document?.preview
        previewState = document?.preview?.state
        previewSubscription = document?.preview?.$state.dropFirst().sink { [weak self] state in
            self?.previewState = state
            self?.refreshContent()
            self?.refreshChrome()
        }
    }

    /// Shows the content row for the document and presentation as they
    /// are now; `rerender` redraws Markdown/SVG from the buffer.
    func refreshContent(rerender: Bool = false) {
        guard let document = shownDocument else { return }
        let content = presentation.content(
            kind: document.kind, preview: previewState, typeName: document.preview?.typeName ?? "This File", textLength: textView.string.utf16.count
        )
        contentHost.show(
            content, source: { textView.string }, name: LeoSFTPServerText.sanitized(document.displayName),
            revealTitle: LeoEditorPresentation.revealTitle(for: document.fileID.host), rerender: rerender
        )
    }

    // MARK: - Disk checks

    /// No timers: the disk is checked when the window becomes key (and by
    /// every save). Observed for every window, since the pane can be built
    /// before it has one.
    private func observeKeyWindow() {
        keyWindowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, self.isViewLoaded, let window = self.view.window, notification.object as? NSWindow === window,
                      let document = self.model.document else { return }
                self.refreshChangeBarsHead(for: document)
                self.refreshStatus(for: document)
                Task { await document.checkDisk() }
            }
        }
    }

    // MARK: - Helpers

    func perform(_ action: LeoEditorBanner.Action) {
        guard let document = model.document else { return }
        switch action {
        case .quitAnyway: model.leaveAnyway?()
        case .compare: onCompare?()
        case .keepMine: Task { await keepMine() }
        case .takeAgents: Task { await takeAgents() }
        case .restore, .saveToRecreate: Task { await restore() }
        case .close: closePane()
        case .dismissError: document.dismissError()
        case .replaceInFile: model.requestReplaceInFile()
        }
    }

    private func openRecent(_ fileID: LeoEditorFileID) {
        if let onSelectRecent { return onSelectRecent(fileID) }
        Task { [weak self] in
            guard let self else { return }
            do {
                try await model.open(fileID)
            } catch {
                LeoEditorAlerts.presentError(error, on: view.window)
            }
            // A cancelled switch leaves the pop-up on the open file.
            refreshChrome()
        }
    }

    func closePane() {
        if let onCloseRequest { return onCloseRequest() }
        let window = view.window
        Task { [weak self] in
            guard let self, await model.close() else { return }
            // Focus goes back to the terminal beside the pane.
            if let controller = window?.windowController as? BaseTerminalController, let surface = controller.focusedSurface {
                Ghostty.moveFocus(to: surface)
            }
        }
    }
}

extension LeoEditorPaneViewController: LeoRowPaneChild {
    var isPaneOpen: Bool { model.isOpen }

    /// Back on screen (B-274): its file may have changed meanwhile.
    func onShown() {
        guard let document = model.document else { return }
        Task { await document.checkDisk() }
    }
}

extension LeoEditorPaneViewController: NSTextViewDelegate {
    /// Once a close is decided, typing is refused before it lands -- before
    /// the text view registers its undo on the document's shared stack, so
    /// nothing stale is left to undo if the close is called off.
    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard model.acceptsEdits else {
            if let document = shownDocument { self.textView.isEditable = isEditable(document) }
            return false
        }
        return true
    }

    /// The buffer has the edit already (and the document its dirty state);
    /// this re-highlights. A change that bypassed `shouldChangeText` once a
    /// close is decided is put back.
    func textDidChange(_ notification: Notification) {
        guard model.acceptsEdits else {
            // A close is decided and the lock hadn't landed yet: put the
            // document's text back and lock now.
            guard let document = shownDocument else { return }
            textView.revertEdit(to: document.text)
            textView.isEditable = isEditable(document)
            return
        }
        textView.highlightEdits()
        changeBarsTextDidChange()
        scheduleStatusRescan()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updateCaretStatus()
    }
}
