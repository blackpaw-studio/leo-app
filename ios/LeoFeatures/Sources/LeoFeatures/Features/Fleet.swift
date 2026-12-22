import ComposableArchitecture
import Foundation
import LeoKit

/// One paired daemon and what the app knows about it right now.
public struct DaemonSession: Equatable, Identifiable, Sendable {
    public var daemon: PairedDaemon
    public var connection: ConnectionStatus = .offline
    public var agents: IdentifiedArrayOf<Agent> = []
    /// The daemon boot the agents' attention revisions belong to.
    public var bootID: String?
    /// Consecutive failed connection attempts; drives the backoff.
    public var failures = 0
    /// What the daemon advertised in its last `hello`.
    public var features = LeoDaemonFeatures.none
    /// The latest machine load sample; `nil` before the first, after a
    /// disconnect, and on a daemon that has none to give.
    public var stats: LeoMachineStats?
    /// The daemon's sidebar sections (`sidebar_layout`); nil on a daemon that
    /// has none to give, and before the first fetch. Read through
    /// `LeoSectionLayout.adopting`, so a late or replayed layout never
    /// regresses a newer one.
    public var layout: LeoSectionLayout?
    /// The daemon answered `machine_stats_unavailable`: no meters, no polling
    /// until it reconnects.
    public var isStatsUnavailable = false
    /// Consecutive polls that got no sample; the sample is dropped once it
    /// is `Fleet.staleAfterMissedPolls` old.
    var missedStatsPolls = 0
    /// What the daemon said about every agent's tasks, and the samples their
    /// ETAs come from (`LeoKit`); `Agent.tasks` is read from here.
    var taskReducer = LeoTaskReducer()
    var taskETA = LeoTaskETA()

    public var id: String { daemon.id }

    /// Whether this daemon can be asked for stats right now.
    var canPollStats: Bool {
        connection.isConnected && features.contains(.machineStats) && !isStatsUnavailable
    }

    /// Whether the daemon can set and resolve agent appearance (leo >= 0.60).
    public var supportsAppearance: Bool { features.contains(.agentAppearance) }

    /// Whether the daemon can move, copy and duplicate agents (`agent_move`).
    public var supportsMove: Bool { features.contains(.agentMove) }

    /// Whether the daemon stores a sidebar layout (`sidebar_layout`).
    public var supportsSections: Bool { features.contains(.sidebarLayout) }

    /// The meters to draw, or `nil` when there are none (old daemon, 503,
    /// no sample yet, disconnected).
    public var meters: [MachineMeter]? {
        guard canPollStats else { return nil }
        return stats?.meters
    }

    public init(daemon: PairedDaemon) {
        self.daemon = daemon
    }
}

/// One daemon's agents as the Agents list shows them.
public struct AgentSection: Equatable, Identifiable, Sendable {
    public let daemon: PairedDaemon
    public let connection: ConnectionStatus
    public let agents: [Agent]
    /// The daemon's sections; nil when it has none (`AgentsSnapshotBuilder`).
    public var layout: LeoSectionLayout?

    public var id: String { daemon.id }

    /// The most urgent attention among the agents; every daemon without
    /// any ranks the same, so those keep name order.
    var attentionRank: AgentPriority {
        guard let first = agents.first, first.priority.needsAttention else { return .working }
        return first.priority
    }
}

/// Every paired daemon's live connection and agents, merged. Connections
/// run only while the app is active (foreground); each reconnects with
/// exponential backoff on the injected clock.
@Reducer
public struct Fleet {
    @ObservableState
    public struct State: Equatable {
        public var isActive = false
        /// The Machines list is on screen.
        public var isShowingStats = false
        @Shared(.appStorage("statsStyle")) public var statsStyle = LeoStatsStyle.default
        public var sessions: IdentifiedArrayOf<DaemonSession> = []
        /// The user's last collapse choice for the floating task panel over Chats; nil until
        /// they toggle it. Kept per device. Read `isProgressPanelCollapsed`.
        @Shared(.progressPanelChoice) public var progressPanelChoice
        /// Chats is at compact width (iPhone, narrow split view); the screen reports it.
        public var isCompactWidth = false
        /// Why the last task dismissal failed; the screen shows it, then clears it.
        public var taskDismissError: String?
        /// Why the last move between sections failed; the screen shows it, then clears it.
        public var sectionError: String?
        /// The time elapsed and ETA text is judged at; ticks every second while
        /// the app is active and a task runs. Views read this, never `Date()`.
        public var progressClock = Date(timeIntervalSince1970: 0)
        /// The progress ticker is running.
        public var isProgressTicking = false

        public init(daemons: [PairedDaemon] = []) {
            sessions = IdentifiedArray(uniqueElements: daemons.map(DaemonSession.init))
        }

        /// Grouped by daemon. Within a daemon, agents needing the user come
        /// first; daemons with such agents come before those without.
        public var sections: [AgentSection] {
            sessions
                .map { session in
                    AgentSection(
                        daemon: session.daemon, connection: session.connection,
                        agents: session.agents.sorted { ($0.priority, $0.displayName, $0.name) < ($1.priority, $1.displayName, $1.name) },
                        layout: session.layout
                    )
                }
                .sorted { lhs, rhs in
                    let (left, right) = (lhs.attentionRank, rhs.attentionRank)
                    if left != right { return left < right }
                    return lhs.daemon.name.localizedStandardCompare(rhs.daemon.name) == .orderedAscending
                }
        }

        /// Stats are fetched only while the Machines list is on screen, the
        /// app is active and the style draws meters.
        var pollsStats: Bool { isActive && isShowingStats && statsStyle.showsMeters }

        /// Samples are only as fresh as the polling that feeds them, so a
        /// list that isn't polling holds none: reopening it never shows an
        /// old one.
        mutating func dropStatsUnlessPolling() {
            guard !pollsStats else { return }
            for id in sessions.ids {
                sessions[id: id]?.stats = nil
                sessions[id: id]?.missedStatsPolls = 0
            }
        }

        public var attentionCount: Int {
            sessions.reduce(0) { $0 + $1.agents.filter(\.priority.needsAttention).count }
        }

        public func agent(_ ref: AgentRef) -> Agent? { sessions[id: ref.daemonID]?.agents[id: ref.name] }
    }

    public enum Action {
        case connect(DaemonSession.ID)
        case connected(DaemonSession.ID, bootID: String?, features: LeoDaemonFeatures, LeoObservedState)
        case daemonAdded(PairedDaemon)
        case daemonRemoved(DaemonSession.ID)
        case daemonsLoaded([PairedDaemon])
        case eventReceived(DaemonSession.ID, LeoObserveEvent)
        /// Refetches one daemon's `/state`, after something (a move) changed it
        /// in a way no event reports.
        case refreshRequested(DaemonSession.ID)
        case retryButtonTapped(DaemonSession.ID)
        /// The event stream skipped a sequence number: events were lost, so
        /// anything kept from events (chat threads) should reload.
        case sequenceGap(DaemonSession.ID)
        /// The connected stream stayed up `LeoReconnectBackoff.defaultStableWindow`
        /// after its hello, so the next drop starts the backoff over (B-475).
        case streamStable(DaemonSession.ID)
        case scenePhaseChanged(isActive: Bool)
        case snapshotLoaded(DaemonSession.ID, LeoObservedState)
        /// A poll got no sample (timeout, network); the last one stands until
        /// `staleAfterMissedPolls` in a row.
        case statsFailed(DaemonSession.ID)
        case statsLoaded(DaemonSession.ID, LeoMachineStats)
        case statsStyleChanged(LeoStatsStyle)
        case statsUnavailable(DaemonSession.ID)
        case statsVisibilityChanged(Bool)
        case streamEnded(DaemonSession.ID, StreamEnd)
        case task
        /// Dismiss a failed task (swipe, panel button).
        case dismissTask(DaemonSession.ID, agent: String, id: String)
        case progressPanelToggled
        case widthClassChanged(isCompact: Bool)
        case progressTicked
        case taskDismissErrorShown
        case taskDismissFailed(String)
        /// A task just finished live (never from a snapshot or replay).
        case taskFinished(DaemonSession.ID, LeoTaskFinish)
        /// A fetched layout; nil when the daemon has none to give.
        case layoutLoaded(DaemonSession.ID, LeoSectionLayout?)
        /// Long press > Move to Section; nil removes the agent from its section.
        case moveToSection(AgentRef, sectionID: String?)
        case sectionLayoutWritten(DaemonSession.ID, LeoSectionLayout)
        /// The write failed; `server` is the daemon's newest layout when it sent one.
        case sectionLayoutWriteFailed(DaemonSession.ID, message: String, server: LeoSectionLayout?)
        case sectionErrorShown
    }

    enum CancelID: Hashable {
        case connection(DaemonSession.ID)
        case stats(DaemonSession.ID)
        case stable(DaemonSession.ID)
        case progressTicker
    }

    /// Seconds between stats samples while the Machines list is open.
    static let statsInterval = Duration.seconds(5)
    /// Elapsed and ETA text moves in whole seconds.
    static let progressInterval = Duration.seconds(1)
    /// Missed polls (15s at the poll interval) after which the last sample is
    /// too old to show.
    static let staleAfterMissedPolls = 3

    @Dependency(\.clientTools) var clientTools
    @Dependency(\.continuousClock) var clock
    @Dependency(\.daemonClient) var daemonClient
    @Dependency(\.progressNow) var now
    @Dependency(\.pairedDaemons) var pairedDaemons
    @Dependency(\.secrets) var secrets

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .connect(let id):
                return connect(id, state: &state)

            case .sequenceGap(let id):
                // Layout events carry the whole layout, but one may have been lost.
                return loadLayout(id, state: state)

            case .connected(let id, let bootID, let features, let snapshot):
                // `failures` is not reset on hello: a daemon that says hello and
                // drops again must keep backing off. `.streamStable` resets it.
                state.sessions[id: id]?.connection = .connected
                state.sessions[id: id]?.features = features
                // A daemon that no longer (or never) advertises sections has no layout to show.
                if !features.contains(.sidebarLayout) { state.sessions[id: id]?.layout = nil }
                state.sessions[id: id]?.isStatsUnavailable = false
                state.sessions[id: id]?.applySnapshot(snapshot, bootID: bootID, now: now())
                return .merge(
                    loadLayout(id, state: state),
                    pollStats(id, state: state),
                    .run { [clock] send in
                        try await clock.sleep(for: LeoReconnectBackoff.defaultStableWindow)
                        await send(.streamStable(id))
                    }
                    .cancellable(id: CancelID.stable(id), cancelInFlight: true)
                )

            case .streamStable(let id):
                state.sessions[id: id]?.failures = 0
                return .none

            case .daemonAdded(let daemon):
                if state.sessions[id: daemon.id] != nil {
                    state.sessions[id: daemon.id] = DaemonSession(daemon: daemon)
                } else {
                    state.sessions.append(DaemonSession(daemon: daemon))
                }
                // A re-paired daemon starts over: its old poll and stability
                // timer must not feed the new session.
                return .merge(
                    .cancel(id: CancelID.stats(daemon.id)), .cancel(id: CancelID.stable(daemon.id)),
                    save(state), connect(daemon.id, state: &state)
                )

            case .daemonRemoved(let id):
                state.sessions.remove(id: id)
                let (secrets, clientTools) = (secrets, clientTools)
                return .merge(
                    .cancel(id: CancelID.connection(id)),
                    .cancel(id: CancelID.stats(id)),
                    .cancel(id: CancelID.stable(id)),
                    save(state),
                    .run { _ in await clientTools.removed(id) },
                    .run { _ in try secrets.delete(id) }
                )

            case .daemonsLoaded(let daemons):
                state.sessions = IdentifiedArray(daemons.map(DaemonSession.init), uniquingIDsWith: { $1 })
                return connectAll(state: &state)

            case .eventReceived(let id, let event):
                let finishes = state.sessions[id: id]?.apply(event, now: now()) ?? []
                return .merge(finishes.map { .send(.taskFinished(id, $0)) })

            case .refreshRequested(let id):
                guard let daemon = state.sessions[id: id]?.daemon else { return .none }
                let (daemonClient, secrets) = (daemonClient, secrets)
                return .merge(
                    .run { send in
                        guard let saved = try secrets.load(daemon.id) else { return }
                        let snapshot = try await daemonClient.fetchState(DaemonConnection(daemon: daemon, secrets: saved))
                        await send(.snapshotLoaded(id, snapshot))
                    } catch: { _, _ in },
                    loadLayout(id, state: state)
                )

            case .retryButtonTapped(let id):
                state.sessions[id: id]?.failures = 0
                return connect(id, state: &state)

            case .scenePhaseChanged(isActive: true):
                state.isActive = true
                return connectAll(state: &state)

            case .scenePhaseChanged(isActive: false):
                state.isActive = false
                for id in state.sessions.ids {
                    state.sessions[id: id]?.failures = 0
                    state.sessions[id: id]?.connection = .offline
                    state.sessions[id: id]?.stats = nil
                }
                return .merge(state.sessions.ids.flatMap {
                    [.cancel(id: CancelID.connection($0)), .cancel(id: CancelID.stats($0)), .cancel(id: CancelID.stable($0))]
                })

            case .snapshotLoaded(let id, let snapshot):
                state.sessions[id: id]?.applySnapshot(snapshot, now: now())
                return .none

            case .statsFailed(let id):
                let missed = (state.sessions[id: id]?.missedStatsPolls ?? 0) + 1
                state.sessions[id: id]?.missedStatsPolls = missed
                if missed >= Self.staleAfterMissedPolls { state.sessions[id: id]?.stats = nil }
                return .none

            case .statsLoaded(let id, let stats):
                state.sessions[id: id]?.stats = stats
                state.sessions[id: id]?.missedStatsPolls = 0
                return .none

            case .statsStyleChanged(let style):
                state.$statsStyle.withLock { $0 = style }
                state.dropStatsUnlessPolling()
                return pollAllStats(state: state)

            case .statsUnavailable(let id):
                state.sessions[id: id]?.isStatsUnavailable = true
                state.sessions[id: id]?.stats = nil
                state.sessions[id: id]?.missedStatsPolls = 0
                return .cancel(id: CancelID.stats(id))

            case .statsVisibilityChanged(let isVisible):
                state.isShowingStats = isVisible
                state.dropStatsUnlessPolling()
                return pollAllStats(state: state)

            case .streamEnded(let id, let end):
                guard state.isActive, state.sessions[id: id] != nil else { return .none }
                state.sessions[id: id]?.stats = nil
                let stopStats: Effect<Action> = .merge(.cancel(id: CancelID.stats(id)), .cancel(id: CancelID.stable(id)))
                switch end {
                case .unauthorized:
                    state.sessions[id: id]?.connection = .unauthorized("This device's token was rejected. Pair it again.")
                    return stopStats
                case .missingCredentials:
                    state.sessions[id: id]?.connection = .unauthorized("No saved token for this daemon. Pair it again.")
                    return stopStats
                case .closed, .failed:
                    let failures = (state.sessions[id: id]?.failures ?? 0) + 1
                    state.sessions[id: id]?.failures = failures
                    state.sessions[id: id]?.connection = .reconnecting(attempt: failures, reason: end.reason)
                    return .merge(
                        stopStats,
                        .run { [clock] send in
                            try await clock.sleep(for: Self.backoff(failures))
                            await send(.connect(id))
                        }
                        .cancellable(id: CancelID.connection(id), cancelInFlight: true)
                    )
                }

            case .dismissTask(let id, let agent, let task):
                guard let daemon = state.sessions[id: id]?.daemon else { return .none }
                let (daemonClient, secrets) = (daemonClient, secrets)
                return .run { _ in
                    guard let saved = try secrets.load(daemon.id) else { throw MissingToken(daemonName: daemon.name) }
                    try await daemonClient.dismissTask(DaemonConnection(daemon: daemon, secrets: saved), agent, task)
                } catch: { error, send in
                    // Already gone: the event that removed it is on its way.
                    if case LeoAgentTaskError.notFound = error { return }
                    await send(.taskDismissFailed(error.localizedDescription))
                }

            case .progressTicked:
                state.progressClock = now()
                return .none

            case .progressPanelToggled:
                let collapsed = state.isProgressPanelCollapsed
                state.$progressPanelChoice.withLock { $0 = !collapsed }
                return .none

            case .widthClassChanged(let isCompact):
                state.isCompactWidth = isCompact
                return .none

            case .taskDismissErrorShown:
                state.taskDismissError = nil
                return .none

            case .taskDismissFailed(let message):
                state.taskDismissError = message
                return .none

            case .taskFinished:
                return .none

            case .layoutLoaded(let id, let layout):
                state.sessions[id: id]?.adoptFetched(layout)
                return .none

            case .moveToSection(let ref, let sectionID):
                return moveToSection(ref, sectionID: sectionID, state: state)

            case .sectionLayoutWritten(let id, let layout):
                state.sessions[id: id]?.adopt(layout)
                return .none

            case .sectionLayoutWriteFailed(let id, let message, let server):
                // Forgotten while the write was in flight: nothing to tell.
                guard state.sessions[id: id] != nil else { return .none }
                if let server { state.sessions[id: id]?.adopt(server) }
                state.sectionError = message
                return .none

            case .sectionErrorShown:
                state.sectionError = nil
                return .none

            case .task:
                let pairedDaemons = pairedDaemons
                return .run { send in
                    await send(.daemonsLoaded((try? pairedDaemons.load()) ?? []))
                }
            }
        }
        Reduce { state, _ in syncProgressTicker(&state) }
    }

    /// Starts the 1 s ticker when the app is active and a task runs, and
    /// cancels it otherwise; a start stamps the clock first so the first
    /// render is never stale.
    private func syncProgressTicker(_ state: inout State) -> Effect<Action> {
        let wantsTicks = state.isActive && state.hasRunningTask
        guard wantsTicks != state.isProgressTicking else { return .none }
        state.isProgressTicking = wantsTicks
        guard wantsTicks else { return .cancel(id: CancelID.progressTicker) }
        state.progressClock = now()
        let clock = clock
        return .run { send in
            for await _ in clock.timer(interval: Self.progressInterval) { await send(.progressTicked) }
        }
        .cancellable(id: CancelID.progressTicker, cancelInFlight: true)
    }

    /// 1s, 2s, 4s, ... capped at 30s.
    public static func backoff(_ attempt: Int) -> Duration {
        .seconds(min(30, 1 << min(max(attempt - 1, 0), 5)))
    }

    private func connectAll(state: inout State) -> Effect<Action> {
        .merge(state.sessions.ids.map { connect($0, state: &state) })
    }

    private func pollAllStats(state: State) -> Effect<Action> {
        .merge(state.sessions.ids.map { pollStats($0, state: state) })
    }

    /// Samples the daemon's load now and every `statsInterval` after, until
    /// cancelled (list hidden, app inactive, disconnect). A failed sample
    /// keeps the last one and retries on the next tick; a daemon that says it
    /// has no stats ends its own loop. Each daemon polls on its own effect,
    /// so one slow or failing machine never holds up another.
    private func pollStats(_ id: DaemonSession.ID, state: State) -> Effect<Action> {
        guard let session = state.sessions[id: id] else { return .none }
        guard state.pollsStats, session.canPollStats else { return .cancel(id: CancelID.stats(id)) }
        let (clock, daemonClient, secrets, daemon) = (clock, daemonClient, secrets, session.daemon)
        return .run { send in
            guard let saved = try secrets.load(daemon.id) else { return }
            let connection = DaemonConnection(daemon: daemon, secrets: saved)
            while !Task.isCancelled {
                do {
                    await send(.statsLoaded(id, try await daemonClient.machineStats(connection)))
                } catch LeoDaemonError.daemon(let code, _, _) where Self.endsStatsPolling(code) {
                    await send(.statsUnavailable(id))
                    return
                } catch is CancellationError {
                    return
                } catch {
                    await send(.statsFailed(id))
                }
                try await clock.sleep(for: Self.statsInterval)
            }
        } catch: { _, _ in }
        .cancellable(id: CancelID.stats(id), cancelInFlight: true)
    }

    /// The daemon says stats won't come: it has none (503), or it refuses this
    /// device's token (401/403), which polling again can't fix.
    private static func endsStatsPolling(_ code: String?) -> Bool {
        guard let code else { return false }
        return [LeoMachineStats.unavailableCode, "unauthorized", "forbidden"].contains(code)
    }

    /// Reads the daemon's layout, when it advertises one. A failed read keeps
    /// what is shown; the next event or reconnect brings the layout.
    private func loadLayout(_ id: DaemonSession.ID, state: State) -> Effect<Action> {
        guard let session = state.sessions[id: id], session.supportsSections else { return .none }
        let (daemonClient, secrets, daemon) = (daemonClient, secrets, session.daemon)
        return .run { send in
            guard let saved = try secrets.load(daemon.id) else { return }
            let layout = try await daemonClient.sectionLayout(DaemonConnection(daemon: daemon, secrets: saved))
            await send(.layoutLoaded(id, layout))
        } catch: { _, _ in }
    }

    /// One write, re-applied once on a 409 (`LeoSectionLayoutWriter`). The
    /// daemon's answer (and its `sidebar_layout_changed` event) is what
    /// updates the list: nothing is shown optimistically.
    private func moveToSection(_ ref: AgentRef, sectionID: String?, state: State) -> Effect<Action> {
        guard let session = state.sessions[id: ref.daemonID], let layout = session.layout else { return .none }
        let operation: LeoSectionOperation = sectionID.map { .moveAgent(ref.name, toSection: $0, index: nil) } ?? .removeAgent(ref.name)
        let (daemonClient, secrets, daemon) = (daemonClient, secrets, session.daemon)
        return .run { send in
            guard let saved = try secrets.load(daemon.id) else { throw MissingToken(daemonName: daemon.name) }
            let client = DaemonSectionClient(connection: DaemonConnection(daemon: daemon, secrets: saved), daemonClient: daemonClient)
            let written = try await LeoSectionLayoutWriter().apply(operation, to: layout, via: client)
            await send(.sectionLayoutWritten(daemon.id, written))
        } catch: { error, send in
            guard !(error is CancellationError) else { return }
            await send(.sectionLayoutWriteFailed(daemon.id, message: error.localizedDescription, server: Self.serverLayout(in: error)))
        }
    }

    /// The daemon's newest layout, when a failed write carried one.
    static func serverLayout(in error: any Error) -> LeoSectionLayout? {
        switch error as? LeoSectionLayoutError {
        case .retryFailed(let server): server
        case .reapplyFailed(_, let server): server
        case .conflict(let current): current
        case nil: nil
        }
    }

    private func save(_ state: State) -> Effect<Action> {
        let daemons = state.sessions.map(\.daemon)
        let pairedDaemons = pairedDaemons
        return .run { _ in try pairedDaemons.save(daemons) }
    }

    /// Opens the daemon's event stream. On `hello` (and on a sequence gap
    /// or a spawn) it fetches `/state` inline, so events that arrive while
    /// the snapshot loads queue up and apply after it. The session counts
    /// as connected only once the `hello` snapshot has loaded.
    private func connect(_ id: DaemonSession.ID, state: inout State) -> Effect<Action> {
        guard state.isActive, let session = state.sessions[id: id] else { return .none }
        if session.failures == 0 { state.sessions[id: id]?.connection = .connecting }
        let daemon = session.daemon
        let (daemonClient, secrets, clientTools) = (daemonClient, secrets, clientTools)
        return .run { send in
            guard let saved = try secrets.load(daemon.id) else {
                await send(.streamEnded(id, .missingCredentials))
                return
            }
            let connection = DaemonConnection(daemon: daemon, secrets: saved)
            /// The agent browser follows the daemon's listing (B-305).
            @Sendable func listed(_ snapshot: LeoObservedState) async -> LeoObservedState {
                await clientTools.agentsListed(daemon.id, Self.statuses(snapshot))
                return snapshot
            }
            var lastSequence: Int?
            for try await event in daemonClient.events(connection) {
                let sequence = event.sequence
                if case .hello(_, _, _, _, let bootID, let features) = event {
                    let advertised = LeoDaemonFeatures(features)
                    let snapshot = try await daemonClient.fetchState(connection)
                    await clientTools.connected(ClientToolsMachine(
                        daemonID: daemon.id, name: daemon.name, endpoint: connection.endpoint, advertisesClientTools: advertised.contains(.clientTools)
                    ))
                    await send(.connected(id, bootID: bootID, features: advertised, await listed(snapshot)))
                    lastSequence = sequence
                    continue
                }
                if sequence >= 0, let lastSequence, sequence > lastSequence + 1 {
                    await send(.sequenceGap(id))
                    await send(.snapshotLoaded(id, await listed(try await daemonClient.fetchState(connection))))
                }
                if sequence >= 0 { lastSequence = sequence }
                await send(.eventReceived(id, event))
                // A spawn's event lacks the harness, and the daemon withheld briefs while they were off.
                if event.needsSnapshotRefetch {
                    await send(.snapshotLoaded(id, await listed(try await daemonClient.fetchState(connection))))
                }
            }
            await send(.streamEnded(id, .closed))
        } catch: { error, send in
            await send(.streamEnded(id, StreamEnd(error)))
        }
        .cancellable(id: CancelID.connection(id), cancelInFlight: true)
    }
}

extension Fleet {
    /// Each listed agent's status by name; an agent the daemon reports no
    /// status for counts as running (only stopped or unlisted agents close
    /// their browsers).
    static func statuses(_ snapshot: LeoObservedState) -> [String: LeoAgentStatus] {
        Dictionary(snapshot.agents.map { ($0.name, $0.status ?? .running) }, uniquingKeysWith: { first, _ in first })
    }
}

extension StreamEnd {
    init(_ error: any Error) {
        switch error {
        case LeoDaemonError.daemon(let code, let message, _) where code == "unauthorized" || code == "forbidden":
            self = .unauthorized(message)
        case LeoDaemonError.transport(let reason):
            self = .failed(reason)
        case LeoDaemonError.timeout:
            self = .failed("The daemon stopped responding")
        default:
            self = .failed(error.localizedDescription)
        }
    }

    var reason: String {
        switch self {
        case .closed: "Connection closed"
        case .failed(let reason), .unauthorized(let reason): reason
        case .missingCredentials: "No saved token"
        }
    }
}

extension DaemonSession {
    /// Replaces the agents with the snapshot's, keeping any attention
    /// already seen at a newer revision (an event that raced the fetch).
    /// Revisions restart with the daemon, so a new `bootID` discards the
    /// attention seen before it.
    mutating func applySnapshot(_ snapshot: LeoObservedState, bootID: String? = nil, now: Date = Date()) {
        if let bootID, bootID != self.bootID {
            self.bootID = bootID
            agents = []
            taskReducer = LeoTaskReducer()
            taskETA = LeoTaskETA()
        }
        taskReducer.apply(snapshot: snapshot.agents)
        let previous = agents
        agents = IdentifiedArray(
            snapshot.agents.map { observed in
                var agent = Agent(observed)
                if let known = previous[id: observed.name]?.attention,
                   known.revision > (agent.attention?.revision ?? Int.min) {
                    agent.attention = known
                }
                return agent
            },
            uniquingIDsWith: { $1 }
        )
        for name in agents.ids { syncTasks(of: name, now: now) }
    }

    /// A layout from an event or a write: kept only when newer than the one held.
    mutating func adopt(_ incoming: LeoSectionLayout) {
        layout = layout?.adopting(incoming) ?? incoming
    }

    /// A fetched layout; nil (no route, or a store that failed at boot) clears it.
    mutating func adoptFetched(_ fetched: LeoSectionLayout?) {
        guard let fetched else {
            layout = nil
            return
        }
        adopt(fetched)
    }

    /// Folds one event in; returns the tasks that just finished live.
    @discardableResult
    mutating func apply(_ event: LeoObserveEvent, now: Date = Date()) -> [LeoTaskFinish] {
        let finishes = taskReducer.apply(event: event)
        applyAgent(event)
        switch event {
        case .sidebarLayoutChanged(_, let layout):
            adopt(layout)
        case .agentTaskChanged(_, _, let name, _, _), .agentStopped(_, _, let name, _):
            syncTasks(of: name, now: now)
        case .snapshot:
            for name in agents.ids { syncTasks(of: name, now: now) }
        default:
            break
        }
        return finishes
    }

    /// Copies an agent's tasks from the reducer onto the agent, and keeps the
    /// ETA samples in step. A task event for an agent not in the snapshot is
    /// ignored (the next snapshot brings it).
    private mutating func syncTasks(of name: String, now: Date) {
        let tasks = taskReducer.tasks(for: name)
        let gone = Set(agents[id: name]?.tasks.map(\.id) ?? []).subtracting(tasks.map(\.id))
        for id in gone { taskETA.forget(agent: name, id: id) }
        for task in tasks { taskETA.observe(agent: name, task: task, now: now) }
        let etas = tasks.reduce(into: [String: Date]()) { $0[$1.id] = taskETA.etaAt(agent: name, task: $1, now: now) }
        update(name) { agent in
            agent.tasks = tasks
            agent.taskETAs = etas
        }
    }

    private mutating func applyAgent(_ event: LeoObserveEvent) {
        switch event {
        case .agentSpawned(_, _, let spawned, let attention, let environments):
            var agent = agents[id: spawned.name] ?? Agent(name: spawned.name)
            agent.status = spawned.status ?? .starting
            agent.daemonDisplayName = spawned.daemonDisplayName
            agent.template = spawned.template ?? agent.template
            agent.startedAt = spawned.startedAt ?? agent.startedAt
            agent.spawnedAt = spawned.spawnedAt ?? agent.spawnedAt
            agent.adopt(attention)
            if let environments { agent.environments = environments.applied(to: agent.environments) }
            agents[id: spawned.name] = agent

        case .agentStateChanged(_, _, let name, let status, _, _, let environments):
            update(name) { agent in
                if let status { agent.status = status }
                if let environments { agent.environments = environments.applied(to: agent.environments) }
            }

        case .agentActivity(_, _, let name, let activity, let currentAction, let attention):
            update(name) { agent in
                agent.activity = activity
                agent.currentAction = currentAction
                agent.adopt(attention)
            }

        case .agentStopped(_, _, let name, _):
            update(name) { agent in
                agent.status = .stopped
                agent.activity = .unknown
                agent.currentAction = nil
            }

        case .agentAppearanceChanged(_, _, let name, let appearance):
            update(name) { $0.appearance = appearance }

        case .agentBrief(_, _, let name, let brief):
            update(name) { $0.brief = brief }

        case .briefConfigChanged(_, let enabled):
            // Off hides every brief at once; on refetches (the daemon withheld them while off).
            if !enabled { for name in agents.ids { update(name) { $0.brief = nil } } }

        case .snapshot(let observed):
            applySnapshot(LeoObservedState(agents: observed))

        case .connected, .disconnected, .hello, .gap, .dispatchChanged, .dispatchRemoved,
             .agentTurnCompleted, .agentUsage, .agentCompaction, .chat, .agentTaskChanged, .agentSeen, .sidebarLayoutChanged, .agentTurnsChanged, .other:
            return
        }
    }

    /// Edits a known agent; an event for an agent not in the snapshot is
    /// ignored (the next snapshot brings it).
    private mutating func update(_ name: String, _ change: (inout Agent) -> Void) {
        guard var agent = agents[id: name] else { return }
        change(&agent)
        agents[id: name] = agent
    }
}

private extension LeoObserveEvent {
    var needsSnapshotRefetch: Bool {
        switch self {
        case .agentSpawned, .briefConfigChanged(_, true): true
        default: false
        }
    }
}
