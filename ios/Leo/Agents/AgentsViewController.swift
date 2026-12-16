import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit
import UIKitNavigation

/// Every agent on every paired daemon, grouped by daemon, attention first.
/// A daemon with sections shows each as its own block, in the section's style:
/// rows, compact rows, tiles, chips, or a Focus card over scrolling helpers.
final class AgentsViewController: UIViewController, UICollectionViewDelegate {
    @UIBindable private var store: StoreOf<AppFeature>
    private var sections: [AgentsListSection] = []
    /// The collection view's sections: a block per section, two for Focus.
    private var layoutSections: [AgentsLayoutPlan.Section] = []
    /// What each item is drawn with. The cell provider asks by item: the data
    /// source has no section identifiers yet while it applies its first snapshot.
    private var cellKinds: [AgentRef: AgentsCellKind] = [:]
    private var agentsByRef: [AgentRef: Agent] = [:]
    /// Whether any daemon is paired: with none, the list says so.
    private var hasDaemons = false
    /// The fleet's progress clock: elapsed and ETA text is judged at this.
    private var clock = Date()
    private var lastRenderedClock: Date?
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<AgentsListSection.ID, AgentsListItem>!

    init(store: StoreOf<AppFeature>) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        title = String(localized: "Agents")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .always
        // The list sections draw their own grouped background; a tiles section has none, so the view supplies it.
        collectionView.backgroundColor = .systemGroupedBackground
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "agents.list"
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        configureDataSource()

        observe { [weak self] in
            guard let self else { return }
            clock = store.fleet.progressClock
            let daemons = store.fleet.sections
            hasDaemons = !daemons.isEmpty
            let selection = store.detail?.ref
            let unreadRefs = Set(store.chats.unreadCounts.unreadAgents.compactMap { id -> AgentRef? in
                guard case .remote(let daemonID) = id.host else { return nil }
                return AgentRef(daemonID: daemonID, name: id.name)
            })
            render(sections: AgentsSnapshotBuilder.build(daemons, selected: selection, revealed: store.revealedStopped, unread: unreadRefs), selection: selection)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Collapsed (iPhone): coming back from an agent clears the highlight.
        if splitViewController?.isCollapsed == true, let selected = collectionView.indexPathsForSelectedItems?.first {
            collectionView.deselectItem(at: selected, animated: animated)
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            guard let self, layoutSections.indices.contains(index) else {
                return NSCollectionLayoutSection.list(using: UICollectionLayoutListConfiguration(appearance: .insetGrouped), layoutEnvironment: environment)
            }
            let section = layoutSections[index]
            return switch section.kind {
            case .list: listSection(section, environment: environment)
            case .tiles: tilesSection(section, environment: environment)
            case .chips: chipsSection(section, environment: environment)
            case .focusHero: focusHeroSection(section)
            case .focusHelpers: focusHelpersSection()
            case .stoppedRow: stoppedRowSection(environment)
            }
        }
    }

    private func listSection(_ section: AgentsLayoutPlan.Section, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in self?.swipeActions(at: indexPath) }
        // A single machine's name and status are on the Machines screen.
        configuration.headerMode = section.showsHeader ? .supplementary : .none
        return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
    }

    /// Tiles wrap to the width: as many columns as fit, each an equal share.
    private func tilesSection(_ section: AgentsLayoutPlan.Section, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let columns = max(1, Int((environment.container.effectiveContentSize.width - 2 * Self.tileInset) / AgentTileCell.width))
        return gridSection(section, columns: columns, height: .estimated(88))
    }

    /// Chips are a two-column grid of 44 pt capsules (one column when narrower than a chip pair needs).
    private func chipsSection(_ section: AgentsLayoutPlan.Section, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let columns = environment.container.effectiveContentSize.width < Self.minimumTwoChipWidth ? 1 : 2
        return gridSection(section, columns: columns, height: .absolute(AgentChipCell.height), spacing: 8)
    }

    private func gridSection(
        _ section: AgentsLayoutPlan.Section, columns: Int, height: NSCollectionLayoutDimension, spacing: CGFloat = 0
    ) -> NSCollectionLayoutSection {
        let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: height))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: height), repeatingSubitem: item, count: columns
        )
        group.interItemSpacing = .fixed(spacing)
        group.contentInsets = .init(top: 0, leading: Self.tileInset, bottom: 0, trailing: Self.tileInset)
        let layoutSection = NSCollectionLayoutSection(group: group)
        layoutSection.interGroupSpacing = spacing
        layoutSection.contentInsets = .init(top: 4, leading: 0, bottom: 12, trailing: 0)
        addHeader(to: layoutSection, if: section.showsHeader)
        return layoutSection
    }

    /// The Focus card: one full-width cell under the block's header.
    private func focusHeroSection(_ section: AgentsLayoutPlan.Section) -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(80))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        group.contentInsets = .init(top: 0, leading: Self.tileInset, bottom: 0, trailing: Self.tileInset)
        let layoutSection = NSCollectionLayoutSection(group: group)
        layoutSection.contentInsets = .init(top: 4, leading: 0, bottom: 8, trailing: 0)
        addHeader(to: layoutSection, if: section.showsHeader)
        return layoutSection
    }

    /// The "N stopped" row: a plain, borderless line under its block.
    private func stoppedRowSection(_ environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.showsSeparators = false
        configuration.backgroundColor = .clear
        return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
    }

    /// The helpers scroll sideways under the card.
    private func focusHelpersSection() -> NSCollectionLayoutSection {
        let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .estimated(120), heightDimension: .absolute(AgentChipCell.height)))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: .init(widthDimension: .estimated(120), heightDimension: .absolute(AgentChipCell.height)), subitems: [item]
        )
        let layoutSection = NSCollectionLayoutSection(group: group)
        layoutSection.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
        layoutSection.interGroupSpacing = 8
        layoutSection.contentInsets = .init(top: 0, leading: Self.tileInset, bottom: 12, trailing: Self.tileInset)
        return layoutSection
    }

    private func addHeader(to layoutSection: NSCollectionLayoutSection, if shown: Bool) {
        guard shown else { return }
        let header = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(44)),
            elementKind: UICollectionView.elementKindSectionHeader, alignment: .top
        )
        // Lines up with the inset-grouped sections' headers.
        header.contentInsets = .init(top: 0, leading: Self.tileInset, bottom: 0, trailing: Self.tileInset)
        layoutSection.boundarySupplementaryItems = [header]
    }

    private static let minimumTwoChipWidth: CGFloat = 200
    private static let tileInset: CGFloat = 16

    private func configureDataSource() {
        let cell = UICollectionView.CellRegistration<AgentCell, AgentRef> { [weak self] cell, _, ref in
            guard let self, let agent = agent(ref) else { return }
            let mode: AgentCell.Mode = switch cellKinds[ref] {
            case .compactRow: .compact
            case .focusCard: .focusCard
            default: .row
            }
            cell.configure(agent: agent, mode: mode, showsRowTiles: showsTiles, now: clock)
        }
        let header = UICollectionView.SupplementaryRegistration<AgentListHeaderCell>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] view, _, indexPath in
            guard let self, let id = dataSource.sectionIdentifier(for: indexPath.section),
                  let section = sections.first(where: { $0.id == id }) else { return }
            view.configure(section.header)
        }
        let tile = UICollectionView.CellRegistration<AgentTileCell, AgentRef> { [weak self] cell, _, ref in
            guard let agent = self?.agent(ref) else { return }
            cell.configure(agent: agent)
        }
        let chip = UICollectionView.CellRegistration<AgentChipCell, AgentRef> { [weak self] cell, _, ref in
            guard let self, let agent = agent(ref) else { return }
            cell.configure(agent: agent, now: clock)
        }
        let stopped = UICollectionView.CellRegistration<StoppedAgentsCell, AgentsListSection.ID> { [weak self] cell, _, id in
            guard let block = self?.sections.first(where: { $0.id == id }) else { return }
            cell.configure(count: block.stoppedCount, isRevealed: block.isStoppedRevealed)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] collectionView, indexPath, item in
            switch item {
            case .stopped(let id):
                return collectionView.dequeueConfiguredReusableCell(using: stopped, for: indexPath, item: id)
            case .agent(let ref):
                switch self?.cellKinds[ref] {
                case .tile: return collectionView.dequeueConfiguredReusableCell(using: tile, for: indexPath, item: ref)
                case .chip, .helper: return collectionView.dequeueConfiguredReusableCell(using: chip, for: indexPath, item: ref)
                default: return collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: ref)
                }
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    /// Whether any row shows an emoji tile, which is wider than the status symbol.
    private var showsTiles: Bool { Self.showsRowTiles(sections) }

    private static func showsRowTiles(_ sections: [AgentsListSection]) -> Bool {
        sections.contains { $0.style.layoutKind == .list && $0.agents.contains { $0.appearance?.emoji != nil } }
    }

    private func agent(_ ref: AgentRef) -> Agent? { agentsByRef[ref] }

    private func render(sections newSections: [AgentsListSection], selection: AgentRef?) {
        let previous = sections
        let previousAgents = agentsByRef
        let previousKinds = cellKinds
        let previousLayout = layoutSections
        sections = newSections
        layoutSections = AgentsLayoutPlan.sections(for: newSections)
        cellKinds = Dictionary(layoutSections.flatMap { section in section.refs.map { ($0, section.cell) } }, uniquingKeysWith: { first, _ in first })
        agentsByRef = Dictionary(
            newSections.flatMap { section in section.agents.map { (AgentRef(daemonID: section.id.daemonID, name: $0.name), $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        var snapshot = NSDiffableDataSourceSnapshot<AgentsListSection.ID, AgentsListItem>()
        for section in layoutSections {
            snapshot.appendSections([section.id])
            snapshot.appendItems(section.items, toSection: section.id)
        }
        let ticked = lastRenderedClock != nil && lastRenderedClock != clock
        lastRenderedClock = clock
        let running = ticked ? Set(agentsByRef.filter { $0.value.tasks.contains(where: \.isRunning) }.keys) : []
        let previousByID = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let restyled = newSections.filter { section in
            guard let old = previousByID[section.id] else { return false }
            return old.header != section.header || old.style != section.style
        }
        let restyledIDs = Set(restyled.map(\.id))
        let reloadedSections = AgentsLayoutPlan.sectionReloads(previous: previousLayout, current: layoutSections, restyled: restyledIDs)
        let plan = AgentsItemRefresh.plan(
            previous: previousAgents, current: agentsByRef, previousKinds: previousKinds, currentKinds: cellKinds,
            rowTilesChanged: Self.showsRowTiles(previous) != showsTiles, runningTasks: running,
            alsoReloaded: Set(layoutSections.filter { reloadedSections.contains($0.id) }.flatMap(\.refs))
        )
        // An item is reloaded or reconfigured, never both: its cell kind may differ between the two.
        let stoppedRows = Self.changedStoppedRows(previous: previous, current: newSections, reloaded: reloadedSections)
        snapshot.reconfigureItems((plan.reconfigure.map(AgentsListItem.agent) + stoppedRows).filter(snapshot.itemIdentifiers.contains))
        if !plan.reload.isEmpty { snapshot.reloadItems(plan.reload.map(AgentsListItem.agent)) }
        snapshot.reloadSections(reloadedSections)
        dataSource.apply(snapshot, animatingDifferences: !previous.isEmpty)
        let shape = { (sections: [AgentsLayoutPlan.Section]) in sections.map { [$0.kind == .list ? 0 : 1, $0.showsHeader ? 1 : 0, $0.cell == .compactRow ? 1 : 0] } }
        if shape(previousLayout) != shape(layoutSections) || !restyled.isEmpty { collectionView.collectionViewLayout.invalidateLayout() }

        if let selection, splitViewController?.isCollapsed == false, let indexPath = dataSource.indexPath(for: .agent(selection)) {
            collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
        }
        updateEmptyState()
    }

    /// The "N stopped" rows whose count or direction changed: redrawn in place
    /// unless their whole section reloads.
    private static func changedStoppedRows(
        previous: [AgentsListSection], current: [AgentsListSection], reloaded: [AgentsListSection.ID]
    ) -> [AgentsListItem] {
        let before = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return current.compactMap { block in
            guard let old = before[block.id], block.stoppedCount > 0, !reloaded.contains(block.id.stopped),
                  old.stoppedCount != block.stoppedCount || old.isStoppedRevealed != block.isStoppedRevealed else { return nil }
            return .stopped(block.id)
        }
    }

    private func updateEmptyState() {
        if !hasDaemons {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "antenna.radiowaves.left.and.right")
            configuration.text = String(localized: "No Daemons Paired")
            configuration.secondaryText = String(localized: "Run leo pair on a machine running Leo, then scan its QR code or paste the pairing code.")
            var button = UIButton.Configuration.prominentGlass()
            button.title = String(localized: "Pair a Daemon")
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.store.send(.pairButtonTapped) }
            contentUnavailableConfiguration = configuration
        } else if sections.allSatisfy({ $0.agents.isEmpty && $0.stoppedCount == 0 }) {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "person.2.slash")
            configuration.text = String(localized: "No Agents")
            configuration.secondaryText = String(localized: "Agents running on your paired daemons appear here.")
            contentUnavailableConfiguration = configuration
        } else {
            contentUnavailableConfiguration = nil
        }
    }

    /// Long press: the shared agent menu (Move/Copy/Duplicate, Appearance).
    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, let ref = dataSource.itemIdentifier(for: indexPath)?.agentRef else { return nil }
        return AgentContextMenu.configuration(for: ref, store: store)
    }

    /// Whether the row can move: gates the swipe action.
    private func offersMove(for ref: AgentRef) -> Bool {
        AgentContextMenu.offering(for: ref, store: store).offersDuplicate
    }

    /// Trailing swipe: Move opens the same choices as a sheet.
    private func swipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let ref = dataSource.itemIdentifier(for: indexPath)?.agentRef, offersMove(for: ref) else { return nil }
        let action = UIContextualAction(style: .normal, title: String(localized: "Move")) { [weak self] _, _, done in
            self?.presentMoveSheet(for: ref, at: indexPath)
            done(true)
        }
        action.image = UIImage(systemName: "arrow.right.circle")
        action.backgroundColor = .systemIndigo
        return UISwipeActionsConfiguration(actions: [action])
    }

    private func presentMoveSheet(for ref: AgentRef, at indexPath: IndexPath) {
        let availability = store.withState { $0.moveAvailability(for: ref.daemonID) }
        let sheet = UIAlertController(title: agent(ref)?.displayName ?? ref.name, message: nil, preferredStyle: .actionSheet)
        for host in availability.hosts {
            sheet.addAction(UIAlertAction(title: String(localized: "Move to \(host)"), style: .default) { [weak self] _ in
                self?.store.send(.moveRequested(ref, .move(to: host)))
            })
        }
        for host in availability.hosts {
            sheet.addAction(UIAlertAction(title: String(localized: "Copy to \(host)"), style: .default) { [weak self] _ in
                self?.store.send(.moveRequested(ref, .copy(to: host)))
            })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Duplicate…"), style: .default) { [weak self] _ in
            self?.store.send(.moveRequested(ref, .duplicate))
        })
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = collectionView
            popover.sourceRect = collectionView.cellForItem(at: indexPath)?.frame ?? .zero
        }
        present(sheet, animated: true)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .agent(let ref): store.send(.agentTapped(ref))
        case .stopped(let id):
            // A row that acts, not a selection: it must not stay highlighted.
            collectionView.deselectItem(at: indexPath, animated: true)
            store.send(.stoppedRowTapped(id))
        case nil: break
        }
    }
}
