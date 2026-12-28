import AVFoundation
import ComposableArchitecture
import LeoFeatures
import LeoKit
import PhotosUI
import UIKit
import UIKitNavigation
import UniformTypeIdentifiers

/// One agent's thread: messages oldest to newest (older pages load when
/// scrolled to the top), a task filter menu, and the composer pinned above
/// the keyboard.
final class ChatThreadViewController: UIViewController, UICollectionViewDelegate {
    /// How close to the top (in points) loads the older page.
    private static let olderPageThreshold: CGFloat = 300
    /// Room kept around a focused ask field when it scrolls into view.
    private static let focusedFieldMargin: CGFloat = 16
    /// The strip's gap to the header and to the messages below it.
    private static let stripMargin: CGFloat = 8
    private static let stripAnimation: TimeInterval = 0.25
    /// Redraw the strip at most this often while output streams in.
    private static let stripRenderInterval: Duration = .milliseconds(100)

    @UIBindable private var store: StoreOf<ChatThread>
    private lazy var collectionView = ChatCollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!
    private lazy var composer = ComposerView(
        store: store.scope(state: \.composer, action: \.composer),
        pick: { [weak self] in self?.pick($0) },
        pasteAttachments: { [weak self] in self?.pickerDelegate.attachPasted($0) },
        editAnnotated: { [weak self] in self?.store.send(.annotatedChipTapped($0)) }
    )
    private let replyBanner = UIButton(configuration: .plain())
    /// Everything but Terminal: the agent's info, the task filter and, while
    /// the strip is hidden, the way to bring it back. The header holds just
    /// these two buttons so a long agent name has room on a phone.
    private let moreButton = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"))
    private let terminalButton = UIBarButtonItem(image: UIImage(systemName: "terminal"))
    private let titleView = ChatThreadTitleView()
    private let stripView = TerminalStripView()
    private let briefHeader = ChatBriefHeaderView()
    /// The list starts under the Brief header while there is one, else at the top of the screen.
    private var collectionTopToView: NSLayoutConstraint!
    private var collectionTopToBrief: NSLayoutConstraint!
    private var stripTopToSafeArea: NSLayoutConstraint!
    private var stripTopToBrief: NSLayoutConstraint!
    private let stripEmulator = StripEmulator()
    @Dependency(\.terminalStripOutput) private var stripOutput
    private var stripTask: Task<Void, Never>?
    private var stripLines: [String] = []
    private var isStripShown = false
    private var stripRenderPending = false
    private let voice = VoicePlayer()
    private var shownIDs: [String] = []
    private var shownItems: [String: LeoChatTranscript.Item] = [:]
    private var shownSignatures: [String: ChatRowSignature] = [:]
    /// The gap above each shown item (`LeoChatTranscript.spacing`).
    private var shownSpacing: [String: CGFloat] = [:]
    private var pendingPlay: String?
    private var settleReveal = SettleReveal()
    /// Whether the list follows its newest message; see `ChatScrollPin`.
    private var pin = ChatScrollPin()
    private var isCorrectingScroll = false
    private var wasSending = false
    /// The full-screen image viewer, while one is up.
    private weak var imageViewer: ChatImageViewerController?
    /// The annotation editor, over the image viewer or the thread.
    private weak var annotator: ImageAnnotatorViewController?
    private var handledFocusRequests = 0
    private var wasSendingAnnotated = false

    init(store: StoreOf<ChatThread>) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.titleView = titleView
        navigationItem.rightBarButtonItems = [moreButton, terminalButton]
        moreButton.accessibilityLabel = String(localized: "More")
        moreButton.accessibilityIdentifier = "chat.more"
        terminalButton.accessibilityLabel = String(localized: "Terminal")
        terminalButton.accessibilityIdentifier = "chat.terminal"
        terminalButton.primaryAction = UIAction(image: terminalButton.image) { [weak self] _ in self?.store.send(.terminalButtonTapped) }
        collectionView.delegate = self
        collectionView.onLayout = { [weak self] in self?.keepPinnedToBottom() }
        collectionView.keyboardDismissMode = .interactive
        collectionView.accessibilityIdentifier = "chat.thread"
        voice.onChange = { [weak self] in self?.reconfigureChangedRows() }

        var banner = UIButton.Configuration.gray()
        banner.image = UIImage(systemName: "xmark.circle.fill")
        banner.imagePlacement = .trailing
        banner.imagePadding = 6
        banner.cornerStyle = .capsule
        banner.buttonSize = .small
        replyBanner.configuration = banner
        replyBanner.addAction(UIAction { [weak self] _ in self?.store.send(.replyCancelled) }, for: .primaryActionTriggered)

        let bottom = UIStackView(arrangedSubviews: [replyBanner, composer])
        bottom.axis = .vertical
        bottom.alignment = .fill
        bottom.spacing = 0
        stripView.translatesAutoresizingMaskIntoConstraints = false
        stripView.alpha = 0
        stripView.isHidden = true
        stripView.onTap = { [weak self] in self?.store.send(.terminalButtonTapped) }
        stripView.onRetry = { [weak self] in self?.store.send(.strip(.terminal(.retryButtonTapped))) }
        stripView.onHide = { [weak self] in self?.store.send(.strip(.toggleTapped)) }
        briefHeader.onToggle = { [weak self] in self?.store.send(.briefToggled) }
        briefHeader.isHidden = true
        for subview in [collectionView, bottom, briefHeader, stripView] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        collectionTopToView = collectionView.topAnchor.constraint(equalTo: view.topAnchor)
        collectionTopToBrief = collectionView.topAnchor.constraint(equalTo: briefHeader.bottomAnchor)
        stripTopToSafeArea = stripView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Self.stripMargin)
        stripTopToBrief = stripView.topAnchor.constraint(equalTo: briefHeader.bottomAnchor, constant: Self.stripMargin)
        NSLayoutConstraint.activate([
            collectionTopToView, stripTopToSafeArea,
            briefHeader.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            briefHeader.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            briefHeader.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stripView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            stripView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: bottom.topAnchor),
            bottom.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottom.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        ])
        configureDataSource()
        // An ask's text field sits in the thread, not the composer: once the
        // keyboard is up, bring the field above it.
        NotificationCenter.default.addObserver(self, selector: #selector(revealFocusedAskField), name: UIResponder.keyboardDidShowNotification, object: nil)
        // "Today" in a time header goes stale at midnight or on a clock or zone change.
        NotificationCenter.default.addObserver(self, selector: #selector(reconfigureTimeHeaders), name: UIApplication.significantTimeChangeNotification, object: nil)

        present(item: $store.scope(state: \.alert, action: \.alert)) { store in
            UIAlertController(store: store)
        }
        navigationDestination(item: $store.scope(state: \.terminal, action: \.terminal)) { store in
            TerminalViewController(store: store)
        }
        observe { [weak self] in self?.render() }
        observe { [weak self] in self?.presentAnnotator() }
        store.send(.task)
    }

    deinit { stripTask?.cancel() }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        subscribeToStrip()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stripTask?.cancel()
        stripTask = nil
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        store.send(.onScreenChanged(true))
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        store.send(.onScreenChanged(false))
        voice.stop()
    }

    private func makeLayout() -> UICollectionViewLayout {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(64))
        let section = NSCollectionLayoutSection(group: .vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)]))
        section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0)
        return UICollectionViewCompositionalLayout(section: section)
    }

    private func configureDataSource() {
        let messageCell = UICollectionView.CellRegistration<ChatMessageCell, String> { [weak self] cell, _, id in
            guard let self, case .message(let message, let position)? = shownItems[id] else { return }
            let model = ChatMessageCell.Model(
                message: message, isAnswering: store.answering.contains(id),
                draft: store.askDrafts[id] ?? LeoChatAskDraft(), questionsDraft: store.questionsDrafts[id],
                questionsError: store.questionsErrors[id], position: position, topSpacing: shownSpacing[id] ?? 0,
                files: store.attachmentFiles, playingAttachmentID: voice.playingID
            )
            cell.configure(model) { [weak self] event in self?.handle(event, message: message) }
        }
        let headerCell = UICollectionView.CellRegistration<ChatTimeHeaderCell, String> { [weak self] cell, _, id in
            guard let self, case .timeHeader(let date, _)? = shownItems[id] else { return }
            cell.configure(date: date, id: id, topSpacing: shownSpacing[id] ?? 0)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] collectionView, indexPath, id in
            if case .timeHeader? = self?.shownItems[id] {
                return collectionView.dequeueConfiguredReusableCell(using: headerCell, for: indexPath, item: id)
            }
            return collectionView.dequeueConfiguredReusableCell(using: messageCell, for: indexPath, item: id)
        }
    }

    private func render() {
        title = store.displayName
        titleView.configure(agentName: store.agentName, displayName: store.displayName, agent: store.agent, daemonName: store.daemon.name)
        renderReplyBanner()
        renderBrief()
        renderStrip()
        renderMoreMenu()

        let items = LeoChatTranscript.items(for: Array(store.messages))
        let ids = items.map(\.id)
        let newItems = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let prepended = !shownIDs.isEmpty && ids.count > shownIDs.count && ids.last == shownIDs.last
        let previousHeight = collectionView.contentSize.height
        shownItems = newItems
        shownSpacing = Dictionary(uniqueKeysWithValues: items.enumerated().map { index, item in
            (item.id, LeoChatTranscript.spacing(above: item, after: index > 0 ? items[index - 1] : nil))
        })
        let changed = takeChangedRows(items: items)

        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(ids)
        snapshot.reconfigureItems(ids.filter { changed.contains($0) })
        dataSource.apply(snapshot, animatingDifferences: false)
        let isFirstFill = shownIDs.isEmpty && !ids.isEmpty
        // Any send (text or voice note) starts as the composer's draft going out.
        if store.composer.isSending, !wasSending { pin.userSent() }
        wasSending = store.composer.isSending
        let isSendingAnnotated = store.annotator?.phase == .sending
        if isSendingAnnotated, !wasSendingAnnotated { pin.userSent() }
        wasSendingAnnotated = isSendingAnnotated
        shownIDs = ids

        collectionView.layoutIfNeeded()
        if prepended {
            // Keep the reader's place when an older page lands on top.
            collectionView.contentOffset.y += collectionView.contentSize.height - previousHeight
        } else if isFirstFill || pin.isPinned {
            if isFirstFill { pin = ChatScrollPin() }
            scrollToBottom()
        }
        revealSettledQuestionCards()
        if let id = pendingPlay, case .loaded(let url) = store.attachmentFiles[id] {
            pendingPlay = nil
            voice.toggle(id: id, url: url)
        }
        renderEmptyState()
        imageViewer?.refresh()
    }

    // MARK: Annotating

    /// Shows the editor over whatever it was opened from. It leaves by itself,
    /// so it also goes when this thread is replaced under it.
    private func presentAnnotator() {
        // Read the store first: returning before that would end the observation,
        // and the next editor would never open.
        guard let editor = store.scope(state: \.annotator, action: \.annotator.presented), annotator == nil else { return }
        let (store, ref) = (store, store.ref)
        let controller = ImageAnnotatorViewController(store: editor, exit: {
            // Another thread's state now: the viewer belongs to this one.
            if store.ref != ref { return .toThread }
            guard store.annotator == nil else { return nil }
            return store.annotatorExit == .toThread ? .toThread : .toOrigin
        })
        controller.onDismissed = { [weak self] in
            guard let self else { return }
            annotator = nil
            focusComposerIfRequested()
            // Opened again while this one was still leaving.
            presentAnnotator()
        }
        annotator = controller
        view.endEditing(true)
        (imageViewer ?? self).present(controller, animated: true)
    }

    private func focusComposerIfRequested() {
        guard store.composerFocusRequests != handledFocusRequests else { return }
        handledFocusRequests = store.composerFocusRequests
        composer.focus()
    }

    // MARK: Terminal strip

    /// The bus holds one subscriber per agent, so the strip holds it only
    /// while the thread is visible.
    private func subscribeToStrip() {
        guard stripTask == nil else { return }
        let stream = stripOutput.output(for: store.ref)
        stripTask = Task { [weak self] in
            for await chunk in stream { self?.applyStrip(chunk) }
        }
    }

    private func applyStrip(_ chunk: TerminalOutput) {
        switch chunk {
        case .reset: stripEmulator.reset(to: store.strip.terminal.size)
        case .bytes(let data): stripEmulator.feed(data)
        }
        scheduleStripRender()
    }

    private func scheduleStripRender() {
        guard !stripRenderPending else { return }
        stripRenderPending = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.stripRenderInterval)
            guard let self else { return }
            stripRenderPending = false
            stripLines = stripEmulator.lines()
            renderStrip()
        }
    }

    private func stripContent() -> TerminalStripView.Content {
        switch store.strip.terminal.phase {
        case .idle, .connecting, .paused: .connecting
        case .live: .live(lines: stripLines)
        case .notRunning: .notRunning
        case .disconnected, .revoked: .unavailable
        }
    }

    private func renderBrief() {
        let rows = AgentBriefRows.make(store.agent?.briefPresentation())
        let hasBrief = !rows.isEmpty
        briefHeader.isHidden = !hasBrief
        // A hidden header still lays out, so with no brief nothing may be pinned to it.
        // Deactivate before activating, so two tops never hold at once.
        if hasBrief {
            collectionTopToView.isActive = false
            stripTopToSafeArea.isActive = false
            collectionTopToBrief.isActive = true
            stripTopToBrief.isActive = true
        } else {
            collectionTopToBrief.isActive = false
            stripTopToBrief.isActive = false
            collectionTopToView.isActive = true
            stripTopToSafeArea.isActive = true
        }
        if hasBrief { briefHeader.configure(rows: rows, isExpanded: store.isBriefExpanded) }
    }

    private func renderStrip() {
        let isKnown = store.agent != nil
        let shouldShow = isKnown && store.strip.isShown
        let stateText = store.agent.map { ChatThreadTitleView.statusLine($0) } ?? ""
        stripView.configure(.init(content: stripContent(), stateText: stateText))
        setStrip(shown: shouldShow)
    }

    /// Slides the strip in or out. The messages' top inset follows it, and
    /// the list only moves if it was resting at its top.
    private func setStrip(shown: Bool) {
        guard shown != isStripShown else { return }
        isStripShown = shown
        stripView.isHidden = false
        view.layoutIfNeeded()
        let inset = shown ? stripView.bounds.height + 2 * Self.stripMargin : 0
        let wasAtTop = collectionView.contentOffset.y <= -collectionView.adjustedContentInset.top + 1
        UIView.animate(withDuration: Self.stripAnimation) {
            self.stripView.alpha = shown ? 1 : 0
            self.collectionView.contentInset.top = inset
            self.collectionView.verticalScrollIndicatorInsets.top = inset
            if wasAtTop { self.collectionView.contentOffset.y = -self.collectionView.adjustedContentInset.top }
        } completion: { _ in
            if !shown { self.stripView.isHidden = true }
        }
    }

    private func renderEmptyState() {
        if store.messages.isEmpty, store.isLoading {
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
        } else if store.messages.isEmpty, let error = store.loadError {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "exclamationmark.bubble")
            configuration.text = String(localized: "Couldn't Load Messages")
            configuration.secondaryText = error
            var button = UIButton.Configuration.bordered()
            button.title = String(localized: "Try Again")
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.store.send(.retryButtonTapped) }
            contentUnavailableConfiguration = configuration
        } else if store.messages.isEmpty {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "bubble.left.and.bubble.right")
            configuration.text = store.taskFilter == nil ? String(localized: "No Messages Yet") : String(localized: "No Output from \(store.taskFilter ?? "")")
            configuration.secondaryText = store.taskFilter == nil ? String(localized: "Say hello to \(store.displayName).") : nil
            contentUnavailableConfiguration = configuration
        } else {
            contentUnavailableConfiguration = nil
        }
    }

    private func renderMoreMenu() {
        let current = store.taskFilter
        let all = UIAction(title: String(localized: "All Messages"), state: current == nil ? .on : .off) { [weak self] _ in
            self?.store.send(.taskFilterChanged(nil))
        }
        let tasks = store.knownTasks.sorted().map { task in
            UIAction(title: task, image: UIImage(systemName: "clock.arrow.circlepath"), state: current == task ? .on : .off) { [weak self] _ in
                self?.store.send(.taskFilterChanged(task))
            }
        }
        let info = UIAction(title: String(localized: "Agent Info"), image: UIImage(systemName: "info.circle")) { [weak self] _ in
            self?.store.send(.infoButtonTapped)
        }
        info.accessibilityIdentifier = "chat.info"
        var sections: [UIMenuElement] = [UIMenu(options: .displayInline, children: [info])]
        if store.agent != nil, !store.strip.isShown {
            let show = UIAction(title: String(localized: "Show Live Terminal"), image: UIImage(systemName: "rectangle.topthird.inset.filled")) { [weak self] _ in
                self?.store.send(.strip(.toggleTapped))
            }
            show.accessibilityIdentifier = "chat.strip.show"
            sections.append(UIMenu(options: .displayInline, children: [show]))
        }
        if !tasks.isEmpty || current != nil {
            let filterIcon = current == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
            sections.append(UIMenu(title: String(localized: "Task Output"), image: UIImage(systemName: filterIcon), children: [all] + tasks))
        }
        moreButton.menu = UIMenu(children: sections)
        moreButton.image = UIImage(systemName: current == nil ? "ellipsis.circle" : "ellipsis.circle.fill")
    }

    private func renderReplyBanner() {
        guard let id = store.replyTo, let message = store.messages[id: id] else {
            replyBanner.isHidden = true
            return
        }
        replyBanner.isHidden = false
        replyBanner.configuration?.title = String(localized: "Replying to \(message.task ?? ChatPresentation.preview(message))")
        replyBanner.configuration?.titleLineBreakMode = .byTruncatingTail
    }

    /// A questions card the user just submitted or dismissed is much shorter
    /// once settled, which can leave it above the screen: bring its top back
    /// into view. A card that settles on its own leaves the scroll alone.
    private func revealSettledQuestionCards() {
        guard let id = settleReveal.settled(in: store.messages, answering: store.answering),
              let indexPath = dataSource.indexPath(for: id),
              let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame else { return }
        let inset = collectionView.adjustedContentInset
        guard frame.minY < collectionView.contentOffset.y + inset.top else { return }
        pin.release()
        let lowest = collectionView.contentSize.height - collectionView.bounds.height + inset.bottom
        let top = min(frame.minY - inset.top - Self.focusedFieldMargin, lowest)
        collectionView.setContentOffset(CGPoint(x: 0, y: max(top, -inset.top)), animated: true)
    }

    private var scrollMetrics: ChatScrollMetrics {
        ChatScrollMetrics(
            offsetY: collectionView.contentOffset.y, contentHeight: collectionView.contentSize.height,
            boundsHeight: collectionView.bounds.height, insetTop: collectionView.adjustedContentInset.top,
            insetBottom: collectionView.adjustedContentInset.bottom
        )
    }

    private func scrollToBottom() {
        collectionView.contentOffset.y = scrollMetrics.bottomOffsetY
    }

    /// Runs after every layout pass of the list: the keyboard or composer
    /// resizing it, and cells settling on their real heights, move the bottom.
    /// A reader mid-drag is left alone.
    private func keepPinnedToBottom() {
        guard !isCorrectingScroll, !collectionView.isDragging, !collectionView.isDecelerating,
              let offset = pin.correction(for: scrollMetrics) else { return }
        isCorrectingScroll = true
        collectionView.contentOffset.y = offset
        isCorrectingScroll = false
    }

    @objc private func revealFocusedAskField() {
        let cells = collectionView.visibleCells.compactMap { $0 as? ChatMessageCell }
        guard let frame = cells.lazy.compactMap({ $0.focusedTextFrame(in: self.collectionView) }).first else { return }
        pin.release()
        collectionView.scrollRectToVisible(frame.insetBy(dx: 0, dy: -Self.focusedFieldMargin), animated: true)
    }

    @objc private func reconfigureTimeHeaders() {
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { if case .timeHeader? = shownItems[$0] { true } else { false } })
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// Rows whose inputs differ from what is on screen; records the new
    /// signatures. Reads `store.state` (not `withState`) so `observe` tracks
    /// every field a row renders from.
    private func takeChangedRows(items: [LeoChatTranscript.Item]) -> Set<String> {
        let signatures = ChatRowSignature.signatures(
            items: items, spacing: shownSpacing.mapValues(Double.init), state: store.state, playingAttachmentID: voice.playingID
        )
        defer { shownSignatures = signatures }
        return ChatRowSignature.changedIDs(previous: shownSignatures, current: signatures)
    }

    /// Voice playback started or stopped: reconfigure only the rows it touches.
    private func reconfigureChangedRows() {
        let items = shownIDs.compactMap { shownItems[$0] }
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems(takeChangedRows(items: items).filter { snapshot.itemIdentifiers.contains($0) })
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func handle(_ event: ChatMessageCell.Event, message: LeoChatMessage) {
        switch event {
        case .choice(let value):
            store.send(.askChoiceTapped(messageID: message.id, value: value))
        case .text(let text):
            store.send(.askTextChanged(messageID: message.id, text))
        case .submit:
            store.send(.askSubmitTapped(messageID: message.id))
        case .replyInstead:
            composer.focus()
        case .questionChoice, .questionText, .questionsSubmit, .questionsDismiss:
            if event.settlesCard { settleReveal.acted(on: message.id) }
            event.questionsAction(messageID: message.id).map { store.send($0) }
        case .annotate(let attachment):
            store.send(.annotateTapped(attachment))
        case .openAttachment(let attachment):
            open(attachment, in: message)
        case .playVoice(let attachment):
            if case .loaded(let url) = store.attachmentFiles[attachment.id] {
                voice.toggle(id: attachment.id, url: url)
            } else {
                pendingPlay = attachment.id
                store.send(.attachmentNeeded(attachment))
            }
        case .reply:
            store.send(.replyTapped(message.id))
            composer.focus()
        }
    }

    private func open(_ attachment: LeoChatAttachment, in message: LeoChatMessage) {
        guard let gallery = LeoChatImageGallery(message: message, tappedID: attachment.id) else {
            open(attachment)
            return
        }
        // An image that hasn't loaded opens too: the viewer asks for it and shows it loading, or why it failed.
        imageViewer = ChatImageViewerController.present(
            from: self, gallery: gallery,
            file: { [weak self] id in self?.store.attachmentFiles[id] ?? .loading },
            need: { [weak self] in self?.store.send(.attachmentNeeded($0)) },
            annotate: { [weak self] in self?.store.send(.annotateTapped($0)) }
        )
    }

    private func open(_ attachment: LeoChatAttachment) {
        guard case .loaded(let url) = store.attachmentFiles[attachment.id] else {
            store.send(.attachmentNeeded(attachment))
            if case .failed(let reason) = store.attachmentFiles[attachment.id] {
                let alert = UIAlertController(title: String(localized: "Couldn't Open \(attachment.filename)"), message: reason, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .cancel))
                present(alert, animated: true)
            }
            return
        }
        present(ChatPresentation.viewer(for: attachment, url: url), animated: true)
    }

    // MARK: UICollectionViewDelegate

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath), case .message(let message, _)? = shownItems[id] else { return }
        // Images show inline, so they load as they scroll into view.
        for attachment in message.attachments where attachment.isImage && attachment.available && store.attachmentFiles[attachment.id] == nil {
            store.send(.attachmentNeeded(attachment))
        }
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool { false }

    /// The status bar tap isn't a drag: let go of the bottom so the list
    /// doesn't fight the scroll back down.
    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        pin.release()
        return true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.isDragging || scrollView.isDecelerating else { return }
        pin.userScrolled(scrollMetrics)
        guard scrollView.contentOffset.y < Self.olderPageThreshold else { return }
        if store.hasMore, !store.isLoadingOlder { store.send(.loadOlderTriggered) }
    }

    // MARK: Picking attachments

    private func pick(_ source: ComposerView.Source) {
        switch source {
        case .camera:
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.delegate = pickerDelegate
            present(picker, animated: true)
        case .photos:
            var configuration = PHPickerConfiguration()
            configuration.filter = .images
            configuration.selectionLimit = 10
            let picker = PHPickerViewController(configuration: configuration)
            picker.delegate = pickerDelegate
            present(picker, animated: true)
        case .files:
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
            picker.allowsMultipleSelection = true
            picker.delegate = pickerDelegate
            present(picker, animated: true)
        }
    }

    private lazy var pickerDelegate = AttachmentPickerDelegate(
        picked: { [weak self] file in self?.store.send(.composer(.attachmentPicked(file))) },
        rejected: { [weak self] reason in self?.store.send(.composer(.attachmentRejected(reason))) }
    )
}

/// Reports each layout pass so the thread can follow its bottom as it moves.
final class ChatCollectionView: UICollectionView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

/// Plays one voice note at a time.
@MainActor
final class VoicePlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private(set) var playingID: String?
    var onChange: () -> Void = {}

    func toggle(id: String, url: URL) {
        if playingID == id {
            stop()
            return
        }
        stop()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.play()
            self.player = player
            playingID = id
        } catch {
            playingID = nil
        }
        onChange()
    }

    func stop() {
        guard player != nil else { return }
        player?.stop()
        player = nil
        playingID = nil
        onChange()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        MainActor.assumeIsolated { stop() }
    }
}
