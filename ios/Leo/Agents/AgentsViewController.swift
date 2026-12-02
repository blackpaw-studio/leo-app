import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit
import UIKitNavigation

/// Every agent on every paired daemon, grouped by daemon, attention first.
/// A daemon with sections shows each as its own block: rows, or a grid of tiles.
final class AgentsViewController: UIViewController, UICollectionViewDelegate {
    @UIBindable private var store: StoreOf<AppFeature>
    private var sections: [AgentsListSection] = []
    private var agentsByRef: [AgentRef: Agent] = [:]
    /// Whether any daemon is paired: with none, the list says so.
    private var hasDaemons = false
    /// The fleet's progress clock: elapsed and ETA text is judged at this.
    private var clock = Date()
    private var lastRenderedClock: Date?
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<AgentsListSection.ID, AgentRef>!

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
            render(sections: AgentsSnapshotBuilder.build(daemons), selection: store.detail?.ref)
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
            guard let self, sections.indices.contains(index) else {
                return NSCollectionLayoutSection.list(using: UICollectionLayoutListConfiguration(appearance: .insetGrouped), layoutEnvironment: environment)
            }
            switch sections[index].density {
            case .rows: return rowsSection(sections[index], environment: environment)
            case .tiles: return tilesSection(sections[index], environment: environment)
            }
        }
    }

    private func rowsSection(_ section: AgentsListSection, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in self?.swipeActions(at: indexPath) }
        // A single machine's name and status are on the Machines screen.
        configuration.headerMode = section.header.hasContent ? .supplementary : .none
        return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
    }

    /// Tiles wrap to the width: as many columns as fit, each an equal share.
    private func tilesSection(_ section: AgentsListSection, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let columns = max(1, Int((environment.container.effectiveContentSize.width - 2 * Self.tileInset) / AgentTileCell.width))
        let height = NSCollectionLayoutDimension.estimated(88)
        let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: height))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: height), repeatingSubitem: item, count: columns
        )
        group.contentInsets = .init(top: 0, leading: Self.tileInset, bottom: 0, trailing: Self.tileInset)
        let layoutSection = NSCollectionLayoutSection(group: group)
        layoutSection.contentInsets = .init(top: 4, leading: 0, bottom: 12, trailing: 0)
        if section.header.hasContent {
            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(44)),
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top
            )
            // Lines up with the inset-grouped sections' headers.
            header.contentInsets = .init(top: 0, leading: Self.tileInset, bottom: 0, trailing: Self.tileInset)
            layoutSection.boundarySupplementaryItems = [header]
        }
        return layoutSection
    }

    private static let tileInset: CGFloat = 16

    private func configureDataSource() {
        let cell = UICollectionView.CellRegistration<AgentCell, AgentRef> { [weak self] cell, _, ref in
            guard let agent = self?.agent(ref) else { return }
            var content = UIListContentConfiguration.subtitleCell()
            let badge = agent.badge
            let style = agent.rowStyle
            switch style.leading {
            case .status(let symbol, let tint):
                content.image = UIImage(systemName: symbol)
                content.imageProperties.tintColor = tint
                content.imageProperties.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title2)
            case .tile(let emoji, let statusTint):
                content.image = AgentRowTile.image(emoji: emoji, statusTint: statusTint)
            }
            // With any tile on screen every row's image gets the tile's width, so names stay aligned.
            if self?.showsTiles == true { content.imageProperties.reservedLayoutSize = AgentRowTile.size }
            content.text = agent.displayName
            content.textProperties.font = .preferredFont(forTextStyle: .headline)
            let progress = agent.progress(now: self?.clock ?? Date())
            content.secondaryText = cell.fittedDetail(progress?.text, suffix: progress?.textSuffix, font: content.secondaryTextProperties.font) ?? agent.summary
            content.secondaryTextProperties.color = .secondaryLabel
            content.secondaryTextProperties.numberOfLines = cell.detailLineLimit(hasTask: progress != nil)
            content.textToSecondaryTextVerticalPadding = 3
            cell.contentConfiguration = content
            cell.setAccessories(badge: agent.priority.needsAttention ? .init(text: badge.label, tint: badge.tint) : nil, indicator: progress?.indicator?.shownOnRow)
            cell.accessibilityIdentifier = "agent.\(agent.name)"
            let spoken = [style.bar?.displayName, progress?.spokenValue].compactMap { $0 }
            cell.accessibilityValue = spoken.isEmpty ? nil : spoken.joined(separator: ", ")
            cell.configurationUpdateHandler = { cell, state in
                var background = UIBackgroundConfiguration.listCell().updated(for: state)
                background.customView = style.bar.map { AgentRowBackground(barColor: $0.uiColor) }
                cell.backgroundConfiguration = background
            }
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
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] collectionView, indexPath, ref in
            if self?.tileRefs.contains(ref) == true {
                return collectionView.dequeueConfiguredReusableCell(using: tile, for: indexPath, item: ref)
            }
            return collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: ref)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    /// Whether any row shows an emoji tile, which is wider than the status symbol.
    private var showsTiles: Bool { Self.showsRowTiles(sections) }

    private static func showsRowTiles(_ sections: [AgentsListSection]) -> Bool {
        sections.contains { $0.density == .rows && $0.agents.contains { $0.appearance?.emoji != nil } }
    }

    /// The agents drawn as tiles. The cell provider asks by item: the data
    /// source has no section identifiers yet while it applies its first snapshot.
    private var tileRefs: Set<AgentRef> {
        Set(sections.filter { $0.density == .tiles }.flatMap { section in section.agents.map { AgentRef(daemonID: section.id.daemonID, name: $0.name) } })
    }

    private func agent(_ ref: AgentRef) -> Agent? { agentsByRef[ref] }

    private func render(sections newSections: [AgentsListSection], selection: AgentRef?) {
        let previous = sections
        let previousAgents = agentsByRef
        let previousTiles = tileRefs
        sections = newSections
        agentsByRef = Dictionary(
            newSections.flatMap { section in section.agents.map { (AgentRef(daemonID: section.id.daemonID, name: $0.name), $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        var snapshot = NSDiffableDataSourceSnapshot<AgentsListSection.ID, AgentRef>()
        for section in newSections {
            snapshot.appendSections([section.id])
            snapshot.appendItems(section.agents.map { AgentRef(daemonID: section.id.daemonID, name: $0.name) }, toSection: section.id)
        }
        let ticked = lastRenderedClock != nil && lastRenderedClock != clock
        lastRenderedClock = clock
        let running = ticked ? Set(agentsByRef.filter { $0.value.tasks.contains(where: \.isRunning) }.keys) : []
        let previousByID = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let restyled = newSections.filter { section in
            guard let old = previousByID[section.id] else { return false }
            return old.header != section.header || old.density != section.density
        }
        let plan = AgentsItemRefresh.plan(
            previous: previousAgents, current: agentsByRef, previousTiles: previousTiles, currentTiles: tileRefs,
            rowTilesChanged: Self.showsRowTiles(previous) != showsTiles, runningTasks: running,
            alsoReloaded: Set(restyled.flatMap { section in section.agents.map { AgentRef(daemonID: section.id.daemonID, name: $0.name) } })
        )
        // An item is reloaded or reconfigured, never both: its cell kind may differ between the two.
        snapshot.reconfigureItems(plan.reconfigure.filter(snapshot.itemIdentifiers.contains))
        if !plan.reload.isEmpty { snapshot.reloadItems(Array(plan.reload)) }
        if !restyled.isEmpty { snapshot.reloadSections(restyled.map(\.id)) }
        dataSource.apply(snapshot, animatingDifferences: !previous.isEmpty)
        let shape = { (sections: [AgentsListSection]) in sections.map { [$0.header.hasContent, $0.density == .tiles] } }
        if shape(previous) != shape(newSections) { collectionView.collectionViewLayout.invalidateLayout() }

        if let selection, splitViewController?.isCollapsed == false, let indexPath = dataSource.indexPath(for: selection) {
            collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
        }
        updateEmptyState()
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
        } else if sections.allSatisfy(\.agents.isEmpty) {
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
        guard let indexPath = indexPaths.first, let ref = dataSource.itemIdentifier(for: indexPath) else { return nil }
        return AgentContextMenu.configuration(for: ref, store: store)
    }

    /// Whether the row can move: gates the swipe action.
    private func offersMove(for ref: AgentRef) -> Bool {
        AgentContextMenu.offering(for: ref, store: store).offersDuplicate
    }

    /// Trailing swipe: Move opens the same choices as a sheet.
    private func swipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let ref = dataSource.itemIdentifier(for: indexPath), offersMove(for: ref) else { return nil }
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
        guard let ref = dataSource.itemIdentifier(for: indexPath) else { return }
        store.send(.agentTapped(ref))
    }
}
