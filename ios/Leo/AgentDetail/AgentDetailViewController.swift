import ComposableArchitecture
import LeoFeatures
import UIKit
import UIKitNavigation

/// One agent: live state, environment, actions, and what's coming next.
final class AgentDetailViewController: UIViewController, UICollectionViewDelegate {
    private typealias Section = AgentDetailSection

    private enum Row: Hashable {
        case header
        case openInClaude
        case value(String)
        case switchEnvironment
        case command(Command)
        case chat, terminal, browser
        /// The prompt box, and what the last control verb reported (B-496).
        case prompt, feedback
        case move(MoveRow)
        case task(String)
        case brief(Int)
    }

    /// B-324: the Move section's rows.
    private enum MoveRow: Hashable {
        case moveTo, copyTo, duplicate
    }

    private enum Command: Hashable {
        case interrupt, compact, clear, restart, start, stop

        init(_ command: AgentCommand) {
            switch command {
            case .interrupt: self = .interrupt
            case .compact: self = .compact
            case .clear: self = .clear
            case .restart: self = .restart
            case .start: self = .start
            case .stop, .setEnvironments: self = .stop
            }
        }

        var agentCommand: AgentCommand {
            switch self {
            case .interrupt: .interrupt
            case .compact: .compact
            case .clear: .clear
            case .restart: .restart
            case .start: .start
            case .stop: .stop
            }
        }
    }

    @UIBindable private var store: StoreOf<AgentDetail>
    @Dependency(\.clientTools) private var clientTools
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<Section, Row>!
    private var values: [String: (label: String, value: String, tint: UIColor?)] = [:]
    private var lastTappedIndexPath: IndexPath?
    private var briefRows: [AgentBriefRow] = []

    init(store: StoreOf<AgentDetail>) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "agent.detail"
        collectionView.keyboardDismissMode = .interactive
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        configureDataSource()

        present(item: $store.scope(state: \.alert, action: \.alert)) { store in
            UIAlertController(store: store)
        }
        present(item: $store.scope(state: \.confirmation, action: \.confirmation)) { [weak self] store in
            let controller = UIAlertController(store: store)
            if let popover = controller.popoverPresentationController, let self {
                popover.sourceView = collectionView
                popover.sourceRect = lastTappedIndexPath.flatMap { self.collectionView.cellForItem(at: $0)?.frame }
                    ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            }
            return controller
        }

        navigationDestination(item: $store.scope(state: \.destination?.terminal, action: \.destination.terminal)) { store in
            TerminalViewController(store: store)
        }
        navigationDestination(item: $store.scope(state: \.destination?.browser, action: \.destination.browser)) { [clientTools] store in
            AgentBrowserViewController(store: store, browser: clientTools.openBrowser(store.agent) as? LeoIOSAgentBrowser)
        }

        observe { [weak self] in
            guard let self else { return }
            render()
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in self?.dismissAction(at: indexPath) }
            // By position among the sections shown: empty ones are not in the snapshot.
            let section = self?.dataSource?.sectionIdentifier(for: index)
            configuration.headerMode = section?.hasHeader == true ? .supplementary : .none
            let layout = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
            if section == .header {
                // The identity block sits on the background, not in a card.
                layout.decorationItems = []
                layout.contentInsets.top = 0
            }
            return layout
        }
    }

    private func configureDataSource() {
        let header = UICollectionView.CellRegistration<AgentHeaderCell, Row> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.configure(name: store.displayName, daemon: store.daemon.name, agent: store.agent)
        }
        let row = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            self?.configure(cell, row)
        }
        let promptRow = UICollectionView.CellRegistration<AgentPromptCell, Row> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.configure(
                draft: store.control.draft, agentName: store.displayName,
                isEnabled: store.controlAvailability.canMessage, canSend: store.canSend, isSending: store.control.isSending,
                onChange: { [weak self] in self?.store.send(.draftChanged($0)) },
                onSend: { [weak self] in self?.store.send(.sendTapped) }
            )
        }
        let taskRow = UICollectionView.CellRegistration<ProgressListCell, Row> { [weak self] cell, _, row in
            self?.configure(cell, task: row)
        }
        let sectionHeader = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = switch self?.dataSource?.sectionIdentifier(for: indexPath.section) {
            case .brief: String(localized: "Brief")
            case .tasks: String(localized: "Tasks")
            case .status: String(localized: "Status")
            case .environment: String(localized: "Environment")
            case .move: String(localized: "Move")
            case .actions: String(localized: "Actions")
            default: nil
            }
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            if case .header = item { return collectionView.dequeueConfiguredReusableCell(using: header, for: indexPath, item: item) }
            if case .task = item { return collectionView.dequeueConfiguredReusableCell(using: taskRow, for: indexPath, item: item) }
            if case .prompt = item { return collectionView.dequeueConfiguredReusableCell(using: promptRow, for: indexPath, item: item) }
            return collectionView.dequeueConfiguredReusableCell(using: row, for: indexPath, item: item)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: sectionHeader, for: indexPath)
        }
    }

    private func configure(_ cell: UICollectionViewListCell, _ row: Row) {
        cell.accessories = []
        cell.accessibilityIdentifier = nil
        switch row {
        case .header, .task, .prompt:
            return
        case .feedback:
            configure(feedback: cell)
        case .brief(let index):
            guard briefRows.indices.contains(index) else { return }
            let brief = briefRows[index]
            var content = UIListContentConfiguration.subtitleCell()
            content.prefersSideBySideTextAndSecondaryText = false
            content.textToSecondaryTextVerticalPadding = 2
            if brief.kind == .updated {
                content = .cell()
                content.text = brief.text
                content.textProperties.font = .preferredFont(forTextStyle: .footnote)
                content.textProperties.color = brief.isMuted ? .tertiaryLabel : .secondaryLabel
            } else {
                // Title above, text below: the text is what the reader came for.
                content.text = brief.kind.title
                content.textProperties.font = .preferredFont(forTextStyle: .caption1)
                content.textProperties.color = .secondaryLabel
                content.secondaryText = brief.text
                content.secondaryTextProperties.font = .preferredFont(forTextStyle: .body)
                content.secondaryTextProperties.color = .label
                content.secondaryTextProperties.numberOfLines = 0
            }
            cell.contentConfiguration = content
            cell.accessibilityIdentifier = "agent.brief.\(index)"
        case .openInClaude:
            var content = UIListContentConfiguration.cell()
            content.image = UIImage(systemName: "arrow.up.forward.app.fill")
            content.text = String(localized: "Open in Claude")
            content.textProperties.color = .tintColor
            content.textProperties.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
            content.secondaryText = String(localized: "Continue the conversation with Remote Control")
            content.prefersSideBySideTextAndSecondaryText = false
            cell.contentConfiguration = content
            let arrow = UIImageView(image: UIImage(systemName: "arrow.up.right"))
            arrow.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
            cell.accessories = [.customView(configuration: .init(customView: arrow, placement: .trailing(), tintColor: .tertiaryLabel))]
            cell.accessibilityIdentifier = "agent.openInClaude"
        case .value(let key):
            guard let value = values[key] else { return }
            var content = UIListContentConfiguration.valueCell()
            content.text = value.label
            content.secondaryText = value.value
            if let tint = value.tint { content.secondaryTextProperties.color = tint }
            content.prefersSideBySideTextAndSecondaryText = value.value.count < 28
            cell.contentConfiguration = content
        case .switchEnvironment:
            var content = UIListContentConfiguration.cell()
            content.text = String(localized: "Switch Environment…")
            content.textProperties.color = store.isBusy ? .tertiaryLabel : .tintColor
            cell.contentConfiguration = content
            if store.isLoadingEnvironments { cell.accessories = [.spinner] }
            cell.accessibilityIdentifier = "agent.switchEnvironment"
        case .command(let command):
            var content = UIListContentConfiguration.cell()
            let (title, symbol, destructive) = switch command {
            case .interrupt: (String(localized: "Interrupt"), "hand.raised.fill", false)
            case .compact: (String(localized: "Compact"), "arrow.down.right.and.arrow.up.left", false)
            case .clear: (String(localized: "Clear"), "trash", true)
            case .restart: (String(localized: "Restart"), "arrow.clockwise", false)
            case .start: (String(localized: "Start"), "play.fill", false)
            case .stop: (String(localized: "Stop"), "stop.fill", true)
            }
            content.text = title
            content.image = UIImage(systemName: symbol)
            let tint: UIColor = !isEnabled(command) ? .tertiaryLabel : destructive ? .systemRed : .tintColor
            content.textProperties.color = tint
            content.imageProperties.tintColor = tint
            cell.contentConfiguration = content
            if store.inFlight == command.agentCommand { cell.accessories = [.spinner] }
            cell.accessibilityIdentifier = "agent.command.\(title.lowercased())"
        case .move(let row):
            var content = UIListContentConfiguration.cell()
            let (title, symbol, id) = switch row {
            case .moveTo: (String(localized: "Move To…"), "arrow.right.circle", "agent.move.to")
            case .copyTo: (String(localized: "Copy To…"), "doc.on.doc", "agent.move.copyTo")
            case .duplicate: (String(localized: "Duplicate…"), "plus.square.on.square", "agent.move.duplicate")
            }
            content.text = title
            content.image = UIImage(systemName: symbol)
            content.textProperties.color = store.isBusy ? .tertiaryLabel : .tintColor
            content.imageProperties.tintColor = content.textProperties.color
            cell.contentConfiguration = content
            cell.accessibilityIdentifier = id
        case .chat:
            var content = UIListContentConfiguration.subtitleCell()
            let moved = store.agent?.isMoved == true
            content.text = String(localized: "Chat")
            content.secondaryText = moved ? String(localized: "Moved — message it on \(store.agent?.movedTo ?? "")") : String(localized: "Message \(store.displayName)")
            content.image = UIImage(systemName: "bubble.left.and.text.bubble.right")
            content.secondaryTextProperties.color = .secondaryLabel
            if moved { Self.dim(&content) }
            cell.contentConfiguration = content
            cell.accessories = moved ? [] : [.disclosureIndicator()]
            cell.accessibilityIdentifier = "agent.chat"

        case .terminal:
            var content = UIListContentConfiguration.subtitleCell()
            content.text = String(localized: "Terminal")
            content.secondaryText = if let moved = store.agent?.movedTo {
                String(localized: "Moved — it runs on \(moved)")
            } else if store.agent?.isStopped == true {
                String(localized: "Stopped — start the agent to watch it")
            } else {
                String(localized: "Watch its tmux session live, read-only")
            }
            content.image = UIImage(systemName: "apple.terminal")
            content.secondaryTextProperties.color = .secondaryLabel
            let moved = store.agent?.isMoved == true
            if moved { Self.dim(&content) }
            cell.contentConfiguration = content
            cell.accessories = moved ? [] : [.disclosureIndicator()]
            cell.accessibilityIdentifier = "agent.terminal"

        case .browser:
            var content = UIListContentConfiguration.subtitleCell()
            content.text = String(localized: "Browser")
            content.secondaryText = String(localized: "Pages \(store.displayName) opens on this iPhone")
            content.image = UIImage(systemName: "globe")
            content.secondaryTextProperties.color = .secondaryLabel
            cell.contentConfiguration = content
            cell.accessories = [.disclosureIndicator()]
            cell.accessibilityIdentifier = "agent.browser"
        }
    }

    /// The line under the prompt box: the denial (with a manual Retry), or what the last verb reported.
    private func configure(feedback cell: UICollectionViewListCell) {
        guard let feedback = store.controlFeedback else { return }
        var content = UIListContentConfiguration.cell()
        switch feedback {
        case .error(let text):
            content.text = text
            content.textProperties.color = .systemRed
        case .notice(let text):
            content.text = text
            content.textProperties.color = .secondaryLabel
        }
        content.textProperties.font = .preferredFont(forTextStyle: .footnote)
        content.textProperties.numberOfLines = 0
        cell.contentConfiguration = content
        cell.accessibilityIdentifier = "agent.prompt.feedback"
        guard store.control.isDenied else { return }
        let retry = UIButton(configuration: .plain(), primaryAction: UIAction(title: String(localized: "Retry")) { [weak self] _ in
            self?.store.send(.retryButtonTapped)
        })
        retry.accessibilityIdentifier = "agent.prompt.retry"
        cell.accessories = [.customView(configuration: .init(customView: retry, placement: .trailing()))]
    }

    /// Whether a command row may be used now; a denied token or another action in flight turns them off.
    private func isEnabled(_ command: Command) -> Bool {
        switch command {
        case .interrupt: store.canInterrupt
        case .compact: store.controlAvailability.canCompact
        case .clear: store.controlAvailability.canClear
        case .restart, .start, .stop: !store.isBusy && !store.control.isSending
        }
    }

    private func configure(_ cell: ProgressListCell, task row: Row) {
        guard case .task(let id) = row, let agent = store.agent, let task = agent.tasks.first(where: { $0.id == id }) else { return }
        var content = UIListContentConfiguration.subtitleCell()
        content.text = task.title
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.secondaryText = agent.taskDetailLine(task, now: store.progressClock)
        content.secondaryTextProperties.color = task.state == .failed ? .systemRed : .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 2
        cell.showBar(task.hasEnded && task.state != .failed ? nil : Agent.style(of: task), in: &content)
        cell.contentConfiguration = content
        cell.accessories = []
        cell.accessibilityIdentifier = "agent.task.\(id)"
    }

    /// Swipe on any ended task (succeeded, failed, cancelled): Dismiss. Running tasks get none.
    private func dismissAction(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard case .task(let id) = dataSource.itemIdentifier(for: indexPath),
              store.agent?.tasks.first(where: { $0.id == id })?.hasEnded == true else { return nil }
        let action = UIContextualAction(style: .destructive, title: String(localized: "Dismiss")) { [weak self] _, _, done in
            self?.store.send(.dismissTaskRequested(id))
            done(true)
        }
        action.image = UIImage(systemName: "xmark")
        return UISwipeActionsConfiguration(actions: [action])
    }

    /// A moved agent's Chat and Terminal rows can't be opened here.
    private static func dim(_ content: inout UIListContentConfiguration) {
        content.textProperties.color = .tertiaryLabel
        content.imageProperties.tintColor = .tertiaryLabel
    }

    private func render() {
        title = store.displayName
        guard let agent = store.agent else {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "questionmark.circle")
            configuration.text = String(localized: "Agent Not Found")
            configuration.secondaryText = String(localized: "\(store.agentName) is no longer on \(store.daemon.name).")
            contentUnavailableConfiguration = configuration
            dataSource.apply(NSDiffableDataSourceSnapshot())
            return
        }
        contentUnavailableConfiguration = nil

        var rows: [(key: String, label: String, value: String, tint: UIColor?)] = [
            ("state", String(localized: "State"), agent.statusText, nil),
        ]
        if agent.priority.needsAttention || agent.attention != nil {
            rows.append(("attention", String(localized: "Attention"), agent.attentionDetail ?? agent.badge.label, agent.priority.needsAttention ? agent.badge.tint : nil))
        }
        if let action = agent.currentActionText { rows.append(("action", String(localized: "Doing"), action, nil)) }
        if let template = agent.template { rows.append(("template", String(localized: "Template"), template, nil)) }
        if let harness = agent.harness { rows.append(("harness", String(localized: "Harness"), harness.capitalized, nil)) }
        rows.append(("connection", String(localized: "Daemon"), "\(store.daemon.name) · \(store.connection.label)", store.connection.isConnected ? nil : store.connection.tint))
        var environmentRows: [(key: String, label: String, value: String, tint: UIColor?)] = [
            ("environments", String(localized: "Environments"), agent.environmentText, nil),
        ]
        if let error = agent.environments?.error { environmentRows.append(("environmentError", String(localized: "Problem"), error, .systemRed)) }
        values = Dictionary((rows + environmentRows).map { ($0.key, (label: $0.label, value: $0.value, tint: $0.tint)) }, uniquingKeysWith: { $1 })

        briefRows = AgentBriefRows.make(agent.briefPresentation())
        let items: [Section: [Row]] = [
            .header: [.header],
            .claude: agent.opensInClaude && !agent.isMoved ? [.openInClaude] : [],
            .prompt: (store.showsPrompt ? [.prompt] : []) + (store.controlFeedback == nil ? [] : [.feedback]),
            .brief: briefRows.indices.map(Row.brief),
            .tasks: agent.tasks.map { .task($0.id) },
            .live: [.chat, .terminal] + (store.showsBrowser && !agent.isMoved ? [.browser] : []),
            .status: rows.map { .value($0.key) },
            .environment: environmentRows.map { .value($0.key) } + (agent.isMoved ? [] : [.switchEnvironment]),
            .move: moveRows(for: agent).map(Row.move),
            .actions: commands(for: agent).map(Row.command),
        ]
        // An empty section is left out, or it would still draw its header.
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections(AgentDetailSectionPlan(itemCounts: items.mapValues(\.count)).sections)
        for section in snapshot.sectionIdentifiers { snapshot.appendItems(items[section] ?? [], toSection: section) }
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// The action rows: Compact and Clear join a live agent's list where the daemon takes control verbs.
    private func commands(for agent: Agent) -> [Command] {
        agent.availableCommands.flatMap { command -> [Command] in
            guard command == .interrupt, store.control.supportsControl else { return [Command(command)] }
            return [.interrupt, .compact, .clear]
        }
    }

    /// What the Move section offers this agent on its daemon.
    private func moveRows(for agent: Agent) -> [MoveRow] {
        guard agent.canMove, store.moves.offersDuplicate else { return [] }
        return (store.moves.hosts.isEmpty ? [] : [.moveTo, .copyTo]) + [.duplicate]
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        let moved = store.agent?.isMoved == true
        switch dataSource.itemIdentifier(for: indexPath) {
        case .chat, .terminal, .browser: return !moved
        case .openInClaude: return true
        case .move: return !store.isBusy
        case .switchEnvironment: return !store.isBusy
        case .command(let command): return isEnabled(command)
        default: return false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        lastTappedIndexPath = indexPath
        switch dataSource.itemIdentifier(for: indexPath) {
        case .openInClaude: store.send(.openInClaudeButtonTapped)
        case .switchEnvironment: store.send(.switchEnvironmentButtonTapped)
        case .command(.interrupt): store.send(.interruptButtonTapped)
        case .command(.compact): store.send(.compactButtonTapped)
        case .command(.clear): store.send(.clearButtonTapped)
        case .command(.restart): store.send(.restartButtonTapped)
        case .command(.start): store.send(.startButtonTapped)
        case .command(.stop): store.send(.stopButtonTapped)
        case .chat: store.send(.chatButtonTapped)
        case .terminal: store.send(.terminalButtonTapped)
        case .browser: store.send(.browserButtonTapped)
        case .move(.moveTo): pickHost(title: String(localized: "Move To"), at: indexPath) { self.store.send(.moveRequested(.move(to: $0))) }
        case .move(.copyTo): pickHost(title: String(localized: "Copy To"), at: indexPath) { self.store.send(.moveRequested(.copy(to: $0))) }
        case .move(.duplicate): store.send(.moveRequested(.duplicate))
        default: break
        }
    }
}

extension AgentDetailViewController {
    /// A sheet of the daemon's hosts; the choice starts the flow.
    private func pickHost(title: String, at indexPath: IndexPath, choose: @escaping (String) -> Void) {
        let sheet = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        for host in store.moves.hosts {
            sheet.addAction(UIAlertAction(title: host, style: .default) { _ in choose(host) })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = collectionView
            popover.sourceRect = collectionView.cellForItem(at: indexPath)?.frame ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }
}

private extension UICellAccessory {
    /// A spinning activity indicator, for the row whose action is running.
    @MainActor static var spinner: UICellAccessory {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.startAnimating()
        return .customView(configuration: .init(customView: indicator, placement: .trailing()))
    }
}

/// The large agent identity at the top of the screen.
final class AgentHeaderCell: UICollectionViewCell {
    private let iconBackground = UIView()
    private let icon = UIImageView()
    private let nameLabel = UILabel()
    private let daemonLabel = UILabel()
    private let badgeContainer = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        iconBackground.layer.cornerRadius = 18
        iconBackground.layer.cornerCurve = .continuous
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 30, weight: .semibold)
        nameLabel.font = .preferredFont(forTextStyle: .title1).withWeight(.bold)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 2
        daemonLabel.font = .preferredFont(forTextStyle: .subheadline)
        daemonLabel.adjustsFontForContentSizeCategory = true
        daemonLabel.textColor = .secondaryLabel
        daemonLabel.textAlignment = .center
        badgeContainer.axis = .horizontal
        badgeContainer.alignment = .center

        for view in [iconBackground, icon] { view.translatesAutoresizingMaskIntoConstraints = false }
        iconBackground.addSubview(icon)
        let stack = UIStackView(arrangedSubviews: [iconBackground, nameLabel, daemonLabel, badgeContainer])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.setCustomSpacing(12, after: iconBackground)
        stack.setCustomSpacing(10, after: daemonLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            iconBackground.widthAnchor.constraint(equalToConstant: 72),
            iconBackground.heightAnchor.constraint(equalToConstant: 72),
            icon.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(name: String, daemon: String, agent: Agent?) {
        let badge = agent?.badge ?? AgentBadge(.stopped)
        icon.image = UIImage(systemName: badge.symbol)
        icon.tintColor = badge.tint
        iconBackground.backgroundColor = badge.tint.withAlphaComponent(0.15)
        nameLabel.text = name
        daemonLabel.text = String(localized: "on \(daemon)")
        badgeContainer.arrangedSubviews.forEach { $0.removeFromSuperview() }
        badgeContainer.addArrangedSubview(BadgeView(text: badge.label, tint: badge.tint))
        accessibilityElements = [nameLabel, daemonLabel, badgeContainer]
    }
}
