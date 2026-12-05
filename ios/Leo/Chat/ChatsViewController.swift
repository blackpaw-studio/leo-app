import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit
import UIKitNavigation

/// The Chats inbox: every thread across paired daemons, the ones that need
/// you first, with filter chips and search. "New chat" picks any agent.
final class ChatsViewController: UIViewController, UICollectionViewDelegate, UISearchResultsUpdating {
    @UIBindable private var store: StoreOf<AppFeature>
    /// What a list entry is: a thread row, or an inbox card (needs-you and done lists).
    private enum Item: Hashable {
        case row(AgentRef)
        case card(LeoAgentID)
    }

    /// A list section's identity: a block of thread rows (stable per daemon and sidebar
    /// section, so a row changing section animates as a move), or one of the card lists.
    private static let filterBarKind = "chats.filter-bar"
    private static let filterBarEstimatedHeight: CGFloat = 96
    /// The side inset of an insetGrouped list section (16 pt on iPhone and in the iPad sidebar column).
    private static let listSideInset: CGFloat = 16

    private enum SectionKey: Hashable {
        case rows(ChatSection.ID)
        case cards(Int)
    }

    private var rows: [ChatRow] = []
    private var daemonSections: [AgentSection] = []
    private var cards: [LeoAgentID: LeoInboxItem] = [:]
    private var cardRows: [LeoAgentID: ChatRow] = [:]
    private var askErrors: [LeoAgentID: String] = [:]
    private var answering: Set<LeoAgentID> = []
    private var shownAnswering: Set<LeoAgentID> = []
    private var inbox = LeoInbox.empty
    private var didScrollForScreenshot = false
    /// What sits in the filter bar's title row: the card lists' first section title (Done's
    /// "Since you looked" with its Clear). Thread-row sections never use it.
    private var barTitle: SectionTitleInfo?
    /// The text above each section that has a header; the bar's own section has none.
    private var headerTitles: [SectionKey: SectionTitleInfo] = [:]
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<SectionKey, Item>!
    private weak var filterBar: ChatFilterBar?
    private var selectedFilter = ChatFilter.all
    private var counts = ChatCounts(needsYou: 0, working: 0)
    private let searchController = UISearchController(searchResultsController: nil)

    init(store: StoreOf<AppFeature>) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        title = String(localized: "Chats")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .always
        let newChat = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            primaryAction: UIAction { [weak self] _ in self?.store.send(.chats(.newChatButtonTapped)) }
        )
        newChat.accessibilityLabel = String(localized: "New Chat")
        navigationItem.rightBarButtonItem = newChat

        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchResultsUpdater = self
        searchController.searchBar.placeholder = String(localized: "Search chats")
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "chats.list"
        collectionView.keyboardDismissMode = .onDrag
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            store.send(.chats(.refresh(store.fleet.sessions.map(\.daemon))))
            refresh.endRefreshing()
        }, for: .valueChanged)
        collectionView.refreshControl = refresh
        configureDataSource()

        present(isPresented: $store.chats.isShowingNewChat) { [store] in
            UINavigationController(rootViewController: NewChatViewController(store: store))
        }

        observe { [weak self] in
            guard let self else { return }
            let all = ChatList.rows(threads: store.chats.threads, unread: store.chats.unreadCounts, sessions: store.fleet.sessions)
            let filter = store.chats.filter ?? .all
            let search = store.chats.searchText
            // Read here so a layout change (an agent moved, a section renamed) re-renders.
            daemonSections = store.fleet.sections
            inbox = store.inbox
            askErrors = store.chats.askErrors
            answering = store.chats.answering
            render(
                all: all, visible: ChatList.visible(all, filter: filter, search: search), filter: filter, search: search,
                selection: store.chat?.ref, hasDaemons: !store.fleet.sessions.isEmpty
            )
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if splitViewController?.isCollapsed == true, let selected = collectionView.indexPathsForSelectedItems?.first {
            collectionView.deselectItem(at: selected, animated: animated)
        }
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        guard text != store.chats.searchText else { return }
        store.send(.chats(.binding(.set(\.searchText, text))))
    }

    /// The filter bar is a layout-level header, so it never depends on which section is first:
    /// sections come and go (a filter, a regroup, a daemon reorder) and the chips stay.
    private func makeLayout() -> UICollectionViewLayout {
        let bar = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(Self.filterBarEstimatedHeight)),
            elementKind: Self.filterBarKind, alignment: .top
        )
        // The list insets its sections; a layout-level header gets no such inset, so match it.
        bar.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: Self.listSideInset, bottom: 0, trailing: Self.listSideInset)
        let layoutConfiguration = UICollectionViewCompositionalLayoutConfiguration()
        layoutConfiguration.boundarySupplementaryItems = [bar]
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            let key = self?.dataSource?.sectionIdentifier(for: index)
            configuration.headerMode = key.flatMap { self?.headerTitles[$0] } == nil ? .none : .supplementary
            // A full trailing swipe dismisses a blocked card (the visible button covers VoiceOver).
            configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in self?.swipeActions(at: indexPath) }
            return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        }, configuration: layoutConfiguration)
    }

    private func configureDataSource() {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, AgentRef> { [weak self] cell, _, ref in
            guard let row = self?.rows.first(where: { $0.ref == ref }) else { return }
            let configuration = ChatInboxConfiguration(row: row)
            cell.contentConfiguration = configuration
            cell.accessories = [.disclosureIndicator()]
            cell.accessibilityIdentifier = "chat.\(row.ref.name)"
            cell.accessibilityLabel = configuration.accessibilityText
        }
        let card = UICollectionView.CellRegistration<UICollectionViewListCell, LeoAgentID> { [weak self] cell, _, id in
            guard let self, let item = cards[id] else { return }
            var configuration = ChatInboxCardConfiguration(item: item, row: cardRows[id], error: askErrors[id], isBusy: answering.contains(id))
            configuration.actions = actions(for: item)
            cell.contentConfiguration = configuration
            cell.accessories = []
            cell.accessibilityIdentifier = "inbox.\(item.id.name)"
            cell.accessibilityLabel = configuration.accessibilityText
        }
        let header = UICollectionView.SupplementaryRegistration<ChatFilterBar>(elementKind: Self.filterBarKind) { [weak self] bar, _, _ in
            guard let self else { return }
            filterBar = bar
            bar.onPick = { [weak self] filter in self?.store.send(.chats(.filterPicked(filter))) }
            bar.onClear = { [weak self] in self?.clearFinished() }
            bar.update(selected: selectedFilter, counts: counts, title: barTitle)
        }
        let sectionHeader = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            let key = self?.dataSource.sectionIdentifier(for: indexPath.section)
            content.text = key.flatMap { self?.headerTitles[$0] }?.text.localizedUppercase
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .row(let ref): collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: ref)
            case .card(let id): collectionView.dequeueConfiguredReusableCell(using: card, for: indexPath, item: id)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == Self.filterBarKind
                ? collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: sectionHeader, for: indexPath)
        }
    }

    private func render(all: [ChatRow], visible: [ChatRow], filter: ChatFilter, search: String, selection: AgentRef?, hasDaemons: Bool) {
        let previous = rows
        let previousCards = cards
        let previousAnswering = shownAnswering
        let previousTitles = headerTitles
        shownAnswering = answering
        selectedFilter = filter
        counts = ChatList.counts(all)
        counts.needsYou = inbox.blocked.count
        let content = content(rows: visible, all: all, filter: filter, search: search)
        rows = visible
        cards = content.cards
        cardRows = Dictionary(all.map { (LeoAgentID(host: .remote($0.ref.daemonID), name: $0.ref.name), $0) }, uniquingKeysWith: { $1 })
        // Only a card list's first section lends its title to the bar; every heading elsewhere is a section header.
        let barSection = content.sections.first.flatMap { section -> SectionKey? in
            if case .cards = section.key { section.key } else { nil }
        }
        barTitle = barSection == nil ? nil : content.sections.first?.title
        headerTitles = Dictionary(
            content.sections.compactMap { section in section.key == barSection ? nil : section.title.map { (section.key, $0) } },
            uniquingKeysWith: { $1 }
        )
        filterBar?.update(selected: filter, counts: counts, title: barTitle)
        var snapshot = NSDiffableDataSourceSnapshot<SectionKey, Item>()
        for section in content.sections {
            snapshot.appendSections([section.key])
            snapshot.appendItems(section.items, toSection: section.key)
        }
        // A renamed section keeps its identity, so its header needs an explicit reload.
        snapshot.reloadSections(snapshot.sectionIdentifiers.filter { key in previousTitles[key] != nil && previousTitles[key] != headerTitles[key] })
        let changedRows = visible.filter { row in previous.first { $0.ref == row.ref } != row }.map { Item.row($0.ref) }
        let changedCards = cards.filter { previousCards[$0.key] != $0.value || askErrors[$0.key] != nil || answering.contains($0.key) || previousAnswering.contains($0.key) }.map { Item.card($0.key) }
        snapshot.reconfigureItems((changedRows + changedCards).filter { snapshot.itemIdentifiers.contains($0) })
        dataSource.apply(snapshot, animatingDifferences: !previous.isEmpty || !previousCards.isEmpty)
        if let selection, splitViewController?.isCollapsed == false, let indexPath = dataSource.indexPath(for: .row(selection)) {
            collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
        }
        let isEmpty = content.sections.allSatisfy(\.items.isEmpty)
        #if DEBUG
        // `-chatsScrolled`: scrolls the list to its end once, for screenshots.
        if ProcessInfo.processInfo.arguments.contains("-chatsScrolled"), !isEmpty, !didScrollForScreenshot {
            didScrollForScreenshot = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, collectionView] in
                guard let self else { return }
                collectionView.layoutIfNeeded()
                if let last = self.dataSource.snapshot().itemIdentifiers.last, let path = self.dataSource.indexPath(for: last) {
                    collectionView.scrollToItem(at: path, at: .bottom, animated: false)
                    collectionView.layoutIfNeeded()
                    let bottom = collectionView.contentSize.height - collectionView.bounds.height + collectionView.adjustedContentInset.bottom
                    collectionView.setContentOffset(CGPoint(x: 0, y: max(0, bottom)), animated: false)
                }
            }
        }
        #endif
        contentUnavailableConfiguration = isEmpty ? emptyState(filter: filter, search: search, hasChats: !all.isEmpty, hasDaemons: hasDaemons) : nil
    }

    /// The list for the chip: inbox cards under Needs you and Done, thread rows elsewhere.
    private func content(rows: [ChatRow], all: [ChatRow], filter: ChatFilter, search: String) -> (sections: [(key: SectionKey, items: [Item], title: SectionTitleInfo?)], cards: [LeoAgentID: LeoInboxItem]) {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        func matching(_ items: [LeoInboxItem]) -> [LeoInboxItem] {
            items.filter { query.isEmpty || $0.agent.localizedCaseInsensitiveContains(query) }
        }
        func byID(_ items: [LeoInboxItem]) -> [LeoAgentID: LeoInboxItem] { Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }) }
        switch filter {
        case .needsYou:
            let blocked = matching(inbox.blocked)
            return ([(.cards(0), blocked.map { .card($0.id) }, nil)], byID(blocked))
        case .done:
            let finished = matching(inbox.finished)
            let unread = finished.filter(\.isUnread)
            let earlier = finished.filter { !$0.isUnread }
            if unread.isEmpty {
                return ([(.cards(0), earlier.map { .card($0.id) }, SectionTitleInfo(text: String(localized: "Earlier")))], byID(finished))
            }
            let titles = [SectionTitleInfo(text: String(localized: "Since you looked"), canClear: true), SectionTitleInfo(text: String(localized: "Earlier"))]
            let groups = [unread, earlier].enumerated().filter { !$0.element.isEmpty }
            return (groups.map { (SectionKey.cards($0.offset), $0.element.map { Item.card($0.id) }, titles[$0.offset]) }, byID(finished))
        case .all, .working:
            let sections = ChatSections.build(rows, daemons: daemonSections, filter: filter, search: search)
            return (sections.map { (.rows($0.id), $0.rows.map { .row($0.ref) }, $0.heading.map { SectionTitleInfo(text: $0.text) }) }, [:])
        }
    }

    private func actions(for item: LeoInboxItem) -> ChatInboxCardActions {
        guard let ref = item.agentRef else { return ChatInboxCardActions() }
        let daemonID = ref.daemonID
        var actions = ChatInboxCardActions()
        actions.openChat = { [weak self] in self?.store.send(.chatOpened(ref)) }
        actions.goToAgent = { [weak self] in self?.store.send(.notificationOpened(ref)) }
        actions.dismiss = { [weak self] in self?.store.send(.chats(.dismissTapped(item))) }
        if case .chatAsk(let message) = item.kind {
            actions.answer = { [weak self] answer in
                self?.store.send(.chats(.askAnswered(daemonID: daemonID, agent: ref.name, messageID: message.id, answer)))
            }
        }
        return actions
    }

    private func blockedCard(at indexPath: IndexPath) -> LeoInboxItem? {
        guard case .card(let id)? = dataSource.itemIdentifier(for: indexPath), let item = cards[id], item.isBlocked else { return nil }
        return item
    }

    private func swipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let item = blockedCard(at: indexPath) else { return nil }
        let dismiss = UIContextualAction(style: .normal, title: String(localized: "Dismiss")) { [weak self] _, _, done in
            self?.store.send(.chats(.dismissTapped(item)))
            done(true)
        }
        dismiss.image = UIImage(systemName: "eye.slash")
        dismiss.backgroundColor = .systemGray
        let configuration = UISwipeActionsConfiguration(actions: [dismiss])
        configuration.performsFirstActionWithFullSwipe = true
        return configuration
    }

    private func clearFinished() {
        store.send(.chats(.clearFinishedTapped(inbox.finished)))
    }

    private func emptyState(filter: ChatFilter, search: String, hasChats: Bool, hasDaemons: Bool) -> UIContentUnavailableConfiguration {
        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .search() }
        var configuration = UIContentUnavailableConfiguration.empty()
        if filter != .all, hasChats {
            let (symbol, text) = switch filter {
            case .needsYou: ("checkmark.circle", String(localized: "Nothing needs you"))
            case .working: ("moon.zzz", String(localized: "Nothing Is Working"))
            case .done, .all: ("tray", String(localized: "Nothing Done Yet"))
            }
            configuration.image = UIImage(systemName: symbol)
            configuration.text = text
            var button = UIButton.Configuration.borderedTinted()
            button.title = String(localized: "All Chats")
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.store.send(.chats(.filterPicked(.all))) }
            configuration.buttonProperties.primaryAction?.accessibilityLabel = String(localized: "All Chats")
            return configuration
        }
        configuration.image = UIImage(systemName: "bubble.left.and.bubble.right")
        configuration.text = String(localized: "No Chats")
        if hasDaemons {
            configuration.secondaryText = String(localized: "Start a chat with any agent on your paired daemons.")
        } else {
            configuration.secondaryText = String(localized: "Pair a machine to chat with its agents.")
            var button = UIButton.Configuration.borderedTinted()
            button.title = String(localized: "Pair a Machine")
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.store.send(.pairButtonTapped) }
        }
        return configuration
    }

    /// A blocked card answers through its own controls; rows and finished cards open the thread.
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        guard case .card(let id)? = dataSource.itemIdentifier(for: indexPath) else { return true }
        return cards[id]?.isBlocked == false
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .row(let ref)?:
            store.send(.chats(.rowTapped(ref)))
        case .card(let id)?:
            guard case .remote(let daemonID) = id.host else { return }
            store.send(.chats(.rowTapped(AgentRef(daemonID: daemonID, name: id.name))))
        case nil:
            break
        }
    }

    /// Long press: the Agents tab's menu. Rows with no agent record (e.g. a
    /// thread whose daemon dropped the agent) get none.
    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first else { return nil }
        if let item = blockedCard(at: indexPath) {
            let dismiss = UIAction(title: String(localized: "Dismiss"), image: UIImage(systemName: "eye.slash")) { [weak self] _ in
                self?.store.send(.chats(.dismissTapped(item)))
            }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in UIMenu(children: [dismiss]) }
        }
        guard case .row(let ref)? = dataSource.itemIdentifier(for: indexPath) else { return nil }
        return AgentContextMenu.configuration(for: ref, store: store)
    }
}

/// The chip row above the inbox: All, Needs you, Working, Done; under Done,
/// the first section's title with its Clear button.
final class ChatFilterBar: UICollectionReusableView {
    var onPick: (ChatFilter) -> Void = { _ in }
    var onClear: () -> Void = {}
    private var buttons: [ChatFilter: UIButton] = [:]
    private let titleLabel = UILabel()
    private let clearButton = UIButton(type: .system)
    private let titleRow = UIStackView()
    private let scroll = UIScrollView()
    private var selectedChip: ChatFilter?
    private var revealedChip: ChatFilter?
    private var revealedWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView()
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        for filter in ChatFilter.allCases {
            let button = UIButton(primaryAction: UIAction { [weak self] _ in self?.onPick(filter) })
            button.accessibilityIdentifier = "chats.filter.\(filter.identifier)"
            buttons[filter] = button
            stack.addArrangedSubview(button)
        }
        titleLabel.font = .preferredFont(forTextStyle: .footnote)
        titleLabel.textColor = .secondaryLabel
        titleLabel.adjustsFontForContentSizeCategory = true
        var clear = UIButton.Configuration.plain()
        clear.title = String(localized: "Clear")
        clear.contentInsets = .zero
        clearButton.configuration = clear
        clearButton.accessibilityIdentifier = "inbox.clear"
        clearButton.addAction(UIAction { [weak self] _ in self?.onClear() }, for: .touchUpInside)
        titleRow.addArrangedSubview(titleLabel)
        titleRow.addArrangedSubview(UIView())
        titleRow.addArrangedSubview(clearButton)
        titleRow.isLayoutMarginsRelativeArrangement = true
        titleRow.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)
        let column = UIStackView(arrangedSubviews: [scroll, titleRow])
        column.axis = .vertical
        column.spacing = 8
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            scroll.heightAnchor.constraint(equalToConstant: 36),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 0),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: 0),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        revealChipIfNeeded()
    }

    /// Brings the selected chip on screen when the selection changes or the chips resize
    /// (their counts load after the first pass); a user's own scrolling is left alone.
    private func revealChipIfNeeded() {
        scroll.layoutIfNeeded()
        guard let chip = selectedChip, scroll.bounds.width > 0, let button = buttons[chip],
              revealedChip != chip || revealedWidth != scroll.contentSize.width else { return }
        revealedChip = chip
        revealedWidth = scroll.contentSize.width
        let maxOffset = max(0, scroll.contentSize.width - scroll.bounds.width)
        let target = min(max(0, button.frame.maxX + 16 - scroll.bounds.width), maxOffset)
        if target > scroll.contentOffset.x { scroll.setContentOffset(CGPoint(x: target, y: 0), animated: false) }
    }

    fileprivate func update(selected: ChatFilter, counts: ChatCounts, title: SectionTitleInfo?) {
        selectedChip = selected
        setNeedsLayout()
        // The chips are measured after this pass; try again once layout has settled.
        DispatchQueue.main.async { [weak self] in self?.revealChipIfNeeded() }
        for (filter, button) in buttons {
            var configuration = filter == selected ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
            configuration.cornerStyle = .capsule
            configuration.title = filter.title(counts: counts)
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
            button.configuration = configuration
            button.isSelected = filter == selected
            button.accessibilityTraits = filter == selected ? [.button, .selected] : .button
        }
        titleRow.isHidden = title == nil
        titleLabel.text = title?.text.localizedUppercase
        clearButton.isHidden = title?.canClear != true
    }
}

private extension ChatFilter {
    var identifier: String {
        switch self {
        case .all: "all"
        case .needsYou: "needsYou"
        case .working: "working"
        case .done: "done"
        }
    }

    func title(counts: ChatCounts) -> String {
        switch self {
        case .all: String(localized: "All")
        case .needsYou: counts.needsYou > 0 ? String(localized: "Needs you (\(counts.needsYou))") : String(localized: "Needs you")
        case .working: counts.working > 0 ? String(localized: "Working (\(counts.working))") : String(localized: "Working")
        case .done: String(localized: "Done")
        }
    }
}

/// The "New chat" sheet: every agent on every paired daemon.
final class NewChatViewController: UIViewController, UICollectionViewDelegate {
    private let store: StoreOf<AppFeature>
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<String, AgentRef>!
    private var sections: [AgentSection] = []

    init(store: StoreOf<AppFeature>) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        title = String(localized: "New Chat")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.store.send(.chats(.binding(.set(\.isShowingNewChat, false))))
        })
        collectionView.delegate = self
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, AgentRef> { [weak self] cell, _, ref in
            guard let agent = self?.sections.first(where: { $0.id == ref.daemonID })?.agents.first(where: { $0.name == ref.name }) else { return }
            var content = UIListContentConfiguration.subtitleCell()
            content.text = agent.displayName
            cell.accessibilityIdentifier = "newChat.\(agent.name)"
            content.secondaryText = agent.statusText
            content.secondaryTextProperties.color = .secondaryLabel
            content.image = UIImage(systemName: agent.badge.symbol)
            content.imageProperties.tintColor = agent.badge.tint
            cell.contentConfiguration = content
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = self?.sections[safe: indexPath.section]?.daemon.name
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, ref in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: ref)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        observe { [weak self] in
            guard let self else { return }
            sections = store.fleet.sections
            var snapshot = NSDiffableDataSourceSnapshot<String, AgentRef>()
            for section in sections {
                snapshot.appendSections([section.id])
                let ordered = section.agents.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
                snapshot.appendItems(ordered.map { AgentRef(daemonID: section.id, name: $0.name) }, toSection: section.id)
            }
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
            dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { _, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.headerMode = .supplementary
            return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let ref = dataSource.itemIdentifier(for: indexPath) else { return }
        store.send(.chats(.newChatPicked(ref)))
    }
}

/// The text above a section, and whether it offers Clear.
private struct SectionTitleInfo: Equatable {
    let text: String
    var canClear = false
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

private extension ChatSection.Heading {
    /// "Assistants", or "Dionysus · Assistants" when several daemons are paired.
    var text: String {
        let name = switch title {
        case .section(let name): name
        case .other: String(localized: "Other")
        }
        return [daemonName, name].compactMap { $0 }.joined(separator: " · ")
    }
}
