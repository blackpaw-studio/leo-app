import Combine
import Foundation
import LeoKit
import OSLog

/// Every configured machine, connected at once: This Mac's local socket
/// plus one SSH tunnel per enabled remote. Each machine has its own
/// connection, generation and retry schedule, so a machine that fails,
/// hangs, or is removed or disabled never blocks or tears down another.
///
/// A failed machine retries on its own with backoff (1s, 2s, 4s … at most
/// 30s apart), at once on wake, a network change or app activation, and on demand. So does
/// one whose daemon stopped answering while its tunnel stayed up. The
/// backoff starts over only after a connection stayed up 30s, so a link
/// that connects and drops again keeps climbing instead of redialing at
/// the initial rate forever. Coming back to Leo also restarts an attempt
/// that started while the user was away (see `recover(because:)`).
@MainActor final class LeoMachineRegistry: ObservableObject {
    /// Blocks until `teardown` finishes or `bound` elapses; true if it finished.
    typealias TeardownWait = @Sendable (_ teardown: Task<Void, Never>, _ bound: Duration) -> Bool

    static let defaultTeardownBound: Duration = .seconds(3)
    /// Consecutive `/health` misses that rebuild a connected machine's tunnel.
    static let healthFailureLimit = 3
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")
    static let initialRetryDelay: UInt64 = 1_000_000_000
    static let maximumRetryDelay: UInt64 = 30_000_000_000

    /// This Mac first, then every remote in Settings order, enabled or not.
    @Published private(set) var machines: [LeoHostID] = [.local]
    @Published private(set) var flavor: LeoAPIFlavor = .legacy
    @Published private var states: [LeoHostID: LeoHostConnectionState] = [:]
    /// Machines whose stream is being redialed past the quiet attempts.
    @Published private var redialing: Set<LeoHostID> = []
    /// Machines that have failed since they were last connected, whether
    /// waiting out a backoff or retrying now.
    private var downMachines: Set<LeoHostID> = []

    let environment: LeoMachineConnectionEnvironment
    private let store: LeoHostStore
    private let sleep: @Sendable (Duration) async throws -> Void
    private let teardownBound: Duration
    private let waitForTeardown: TeardownWait
    private let attention: LeoUserAttention
    private let connectionTarget: (LeoHostID, Int, LeoHostConnectionState) -> Void
    /// A monotonic clock in nanoseconds: how long a connection stayed up.
    private let uptime: @Sendable () -> UInt64
    /// Wall-clock time, for "last seen" stamps.
    private let now: @Sendable () -> Date
    /// When each machine last left `.connected` (dropped, failed or was
    /// turned off): the offline UI's "last seen N min ago".
    private var lastConnected: [LeoHostID: Date] = [:]

    /// Every remote machine's saved configuration, in Settings order.
    private(set) var configurations: [LeoHostConfiguration] = []
    private var connections: [LeoHostID: LeoMachineConnection] = [:]
    private var generations: [LeoHostID: Int] = [:]
    private var latestGeneration = 0
    /// Each machine's reconnect delays; see `LeoReconnectBackoff`.
    private var backoffs: [LeoHostID: LeoReconnectBackoff] = [:]
    /// Consecutive `/health` misses on each machine's current connection.
    private var healthFailures: [LeoHostID: Int] = [:]
    /// Per-host command limiters and `git version` caches (`LeoMachineRegistry+Exec`),
    /// dropped with the machine's connection.
    var commandLimiters: [LeoHostID: LeoCommandLimiter] = [:]
    var gitVersionCaches: [LeoHostID: LeoGitVersionCache] = [:]
    /// The connections with a `/health` probe outstanding: at most one each,
    /// so reports that arrive together (a Wi-Fi drop fires wake, path and
    /// activation) share one answer and one miss.
    private var probesInFlight: Set<ProbeKey> = []

    private struct ProbeKey: Hashable {
        let host: LeoHostID
        let generation: Int
    }
    private var pendingRetries: [LeoHostID: Task<Void, Never>] = [:]
    /// Teardowns of retired connections by configuration id, which names
    /// the machine's sockets: its next connection (after an edit, a rename,
    /// or a remove and re-add) launches only once the old tunnel is gone.
    private var retiredTeardowns: [UUID: Task<Void, Never>] = [:]
    /// Keeps the wake, network, activation and unlock reports coming.
    private var recoveryObservation: AnyObject?
    private var isStarted = false
    private var isShutDown = false

    /// `connectionTarget` fires synchronously for every state a machine's
    /// current connection publishes, tagged with that attempt's generation.
    init(
        store: LeoHostStore,
        environment: LeoMachineConnectionEnvironment,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        recoveryTriggers: any LeoRecoveryTriggerSource = LeoSystemRecoveryTriggers(),
        attention: LeoUserAttention = .system,
        teardownBound: Duration = LeoMachineRegistry.defaultTeardownBound,
        waitForTeardown: @escaping TeardownWait = LeoMachineRegistry.blockingWait,
        uptime: @escaping @Sendable () -> UInt64 = { DispatchTime.now().uptimeNanoseconds },
        now: @escaping @Sendable () -> Date = { Date() },
        connectionTarget: @escaping (LeoHostID, Int, LeoHostConnectionState) -> Void = { _, _, _ in }
    ) {
        self.uptime = uptime
        self.now = now
        self.store = store
        self.environment = environment
        self.sleep = sleep
        self.teardownBound = teardownBound
        self.waitForTeardown = waitForTeardown
        self.attention = attention
        self.connectionTarget = connectionTarget
        loadConfigurations()
        // Sources report off the main actor without waiting on it (see the
        // quit-deadlock notes); hop here.
        recoveryObservation = recoveryTriggers.start { [weak self] trigger in
            Task { @MainActor in self?.recover(because: trigger) }
        }
    }

    // MARK: - Reading

    /// Nil for a machine that isn't configured.
    func status(for host: LeoHostID) -> LeoMachineStatus? {
        Self.status(for: host, machines: machines, states: states, redialing: redialing, configurations: configurations)
    }

    /// Every machine's status, emitted whenever a machine is added or
    /// removed, enabled or disabled, or its connection changes.
    var machineStatuses: AnyPublisher<[LeoHostID: LeoMachineStatus], Never> {
        Publishers.CombineLatest3($machines, $states, $redialing)
            .map { [weak self] machines, states, redialing in
                guard let self else { return [:] }
                return Dictionary(machines.compactMap { host in
                    Self.status(for: host, machines: machines, states: states, redialing: redialing, configurations: self.configurations)
                        .map { (host, $0) }
                }, uniquingKeysWith: { first, _ in first })
            }
            .eraseToAnyPublisher()
    }

    private static func status(
        for host: LeoHostID, machines: [LeoHostID], states: [LeoHostID: LeoHostConnectionState],
        redialing: Set<LeoHostID>, configurations: [LeoHostConfiguration]
    ) -> LeoMachineStatus? {
        guard machines.contains(host) else { return nil }
        if case .remote(let name) = host, configurations.first(where: { $0.name == name })?.isEnabled == false { return .disabled }
        switch states[host] ?? .connecting {
        case .connecting: return .connecting
        case .connected: return redialing.contains(host) ? .connecting : .connected
        case .failed(let message, _): return .failed(message)
        }
    }

    /// The full state of the machine's current connection, with its socket
    /// path or failure hint; nil before it connects and for a disabled or
    /// unknown machine.
    func connectionState(for host: LeoHostID) -> LeoHostConnectionState? {
        states[host]
    }

    /// Every machine's connection state as it changes, emitted before it is
    /// stored (like any `@Published`): read the emitted value, not the
    /// registry.
    var connectionStates: AnyPublisher<[LeoHostID: LeoHostConnectionState], Never> { $states.eraseToAnyPublisher() }

    /// The saved configuration of a remote machine; nil for This Mac.
    func configuration(for host: LeoHostID) -> LeoHostConfiguration? {
        guard case .remote(let name) = host else { return nil }
        return configurations.first { $0.name == name }
    }

    /// When `host` was last connected, stamped as it left `.connected`;
    /// nil if it never was, or while it is connected for the first time.
    func lastConnectedAt(for host: LeoHostID) -> Date? { lastConnected[host] }

    private func stampIfLeavingConnected(_ host: LeoHostID, to next: LeoHostConnectionState?) {
        guard case .connected = states[host] else { return }
        if case .connected = next { return }
        lastConnected[host] = now()
    }

    /// Changes whenever `host`'s connection is replaced or torn down, and
    /// never because of another machine. Generations come from one counter,
    /// so a machine removed and added again never reuses one.
    func generation(for host: LeoHostID) -> Int {
        generations[host] ?? 0
    }

    /// The Machines settings pane's draft. Saving it reloads only the
    /// machines whose settings changed; Test Connection never touches a
    /// live connection.
    func makeSettingsModel() -> LeoMachinesSettingsModel {
        LeoMachinesSettingsModel(store: store, tester: LeoMachineConnectionTester(environment: environment)) { [weak self] in
            self?.reload()
        }
    }

    /// Saves `host` as enabled or disabled and reloads (a header's Disable).
    /// This Mac, an unknown machine, or one already in that state changes
    /// nothing and returns false; a save the store refuses throws.
    @discardableResult
    func setEnabled(_ host: LeoHostID, _ isEnabled: Bool) throws -> Bool {
        guard let configuration = configuration(for: host), configuration.isEnabled != isEnabled else { return false }
        let updated = configurations.map { $0.id == configuration.id ? $0.settingEnabled(isEnabled) : $0 }
        try store.save(updated)
        reload()
        return true
    }

    // MARK: - Lifecycle

    /// Connects This Mac and every enabled remote. Runs once.
    func start(flavor: LeoAPIFlavor) {
        guard !isStarted, !isShutDown else { return }
        isStarted = true
        self.flavor = flavor
        open(.local)
        reload()
    }

    /// Re-reads the saved machines after Settings saves. A removed or
    /// disabled machine is torn down, an edited one reconnects with its new
    /// settings, a new or re-enabled one connects, and every other machine
    /// is left exactly as it is.
    func reload() {
        guard !isShutDown else { return }
        loadConfigurations()
        guard isStarted else { return }
        let wanted = Dictionary(configurations.filter(\.isEnabled).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let stale = connections.compactMap { host, connection -> LeoHostID? in
            guard case .remote(let configuration) = connection.target else { return nil }
            return wanted[configuration.name] == configuration ? nil : host
        }
        stale.forEach(retire)
        for configuration in configurations where configuration.isEnabled && connections[.remote(configuration.name)] == nil {
            open(.remote(configuration))
        }
    }

    /// Connects `host` again now, replacing any attempt in flight, and starts
    /// its backoff over: a header's Reconnect, or This Mac after the app
    /// restarted its own daemon. A disabled or unknown machine is ignored.
    func reconnect(_ host: LeoHostID) {
        guard !isShutDown, let connection = connections[host] else { return }
        cancelRetry(for: host)
        backoffs[host] = nil
        connection.connect(userPresent: true)
    }

    /// `host`'s daemon stopped answering while its connection stayed up
    /// (its event stream ended, or a wake check failed): the machine fails
    /// like a dead tunnel and retries on the same backoff, which only a
    /// connection that stays up 30s starts over (This Mac reconnects at once
    /// whether or not its daemon is there). Ignored unless the machine is
    /// connected.
    func daemonStoppedAnswering(_ host: LeoHostID, reason: String) {
        guard !isShutDown, let connection = connections[host], Self.isConnected(connection.state) else { return }
        Self.logger.log("rebuild host=\(host.displayName, privacy: .public) reason=daemon-stopped-answering detail=\(reason, privacy: .public)")
        connection.daemonStoppedAnswering(reason: reason)
    }

    /// One `/health` answer for `host`'s connection `generation`, from a
    /// stream redial or a wake, network or activation probe. A miss is a slow
    /// link; the third in a row means the daemon (or the tunnel to it) is
    /// gone, so the machine fails like a dead tunnel and rebuilds on its
    /// backoff. A hit, or a new connection, starts the count over. An answer
    /// for a connection already replaced, or for a machine that isn't
    /// connected, says nothing.
    func recordHealth(_ host: LeoHostID, generation: Int, ok: Bool) {
        guard !isShutDown, let connection = connections[host], connection.generation == generation,
              Self.isConnected(connection.state) else { return }
        guard !ok else {
            healthFailures[host] = nil
            return
        }
        let misses = healthFailures[host, default: 0] + 1
        guard misses >= Self.healthFailureLimit else {
            healthFailures[host] = misses
            return
        }
        healthFailures[host] = nil
        daemonStoppedAnswering(host, reason: "Daemon stopped answering (\(misses) health checks in a row failed)")
    }

    /// `host`'s event stream is being redialed over its live tunnel and the
    /// redial has failed more than twice: the header shows "connecting"
    /// (through `machineStatuses` only) while the connection itself stays as
    /// it is. A report about a replaced connection is ignored, and any new
    /// connection state clears it.
    func setRedialing(_ host: LeoHostID, generation: Int, isRedialing: Bool) {
        guard !isShutDown, connections[host]?.generation == generation else { return }
        if isRedialing { redialing.insert(host) } else { redialing.remove(host) }
    }

    /// Reconnects every machine that is down, including one whose retry is in
    /// flight (Agents ▸ Reconnect, a banner's Retry). A connected machine and
    /// a first connect are left alone.
    func reconnectUnavailable() {
        downMachines.forEach(reconnect)
    }

    /// The quit hook: tears every tunnel down at once (and waits on any
    /// still retiring from a Settings edit, and on `extra` -- the agent
    /// browsers' port forwards), blocking until they are all confirmed gone,
    /// bounded by `teardownBound` in total (never per machine). `extra` must
    /// not need the main actor, which this blocks. Returns false when the
    /// bound ran out first; a child still exiting then clears its own reap
    /// record when it does exit.
    @discardableResult
    func shutdown(alsoAwaiting extra: [Task<Void, Never>] = []) -> Bool {
        guard !isShutDown else { return true }
        isShutDown = true
        pendingRetries.values.forEach { $0.cancel() }
        pendingRetries = [:]
        let retiring = Array(connections.values)
        let barriers = retiring.map { $0.shutdown() } + retiredTeardowns.values + extra
        retiring.forEach { generations[$0.host] = nextGeneration() }
        let teardown = Task.detached(priority: .userInitiated) {
            for barrier in barriers { await barrier.value }
        }
        let finished = waitForTeardown(teardown, teardownBound)
        if finished { retiring.forEach { $0.clearOrphanRecord() } }
        return finished
    }

    /// The production `TeardownWait`: a semaphore with a timeout.
    nonisolated static func blockingWait(for teardown: Task<Void, Never>, upTo bound: Duration) -> Bool {
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            await teardown.value
            semaphore.signal()
        }
        let (seconds, attoseconds) = bound.components
        let nanoseconds = Int(seconds) * 1_000_000_000 + Int(attoseconds / 1_000_000_000)
        return semaphore.wait(timeout: .now() + .nanoseconds(nanoseconds)) == .success
    }

    // MARK: - Connections

    private func loadConfigurations() {
        configurations = store.load()
        machines = [.local] + configurations.map { .remote($0.name) }
    }

    private func open(_ target: LeoMachineConnection.Target) {
        let host = target.host
        let connection = LeoMachineConnection(
            target: target,
            environment: environment,
            previousTeardown: target.configurationID.flatMap { retiredTeardowns.removeValue(forKey: $0) },
            attention: attention,
            nextGeneration: { [weak self] in self?.nextGeneration() ?? 0 },
            onState: { [weak self] generation, state in self?.receive(state, generation: generation, for: host) }
        )
        connections[host] = connection
        connection.connect()
    }

    /// Tears down `host`'s connection only; its in-flight work reads as stale.
    private func retire(_ host: LeoHostID) {
        cancelRetry(for: host)
        backoffs[host] = nil
        healthFailures[host] = nil
        commandLimiters[host] = nil
        gitVersionCaches[host] = nil
        redialing.remove(host)
        downMachines.remove(host)
        stampIfLeavingConnected(host, to: nil)
        states[host] = nil
        guard let connection = connections.removeValue(forKey: host) else { return }
        let teardown = connection.shutdown()
        if let id = connection.target.configurationID { retiredTeardowns[id] = teardown }
        generations[host] = nextGeneration()
    }

    private func nextGeneration() -> Int {
        latestGeneration += 1
        return latestGeneration
    }

    private func receive(_ state: LeoHostConnectionState, generation: Int, for host: LeoHostID) {
        guard !isShutDown, connections[host]?.generation == generation else { return }
        stampIfLeavingConnected(host, to: state)
        states[host] = state
        generations[host] = generation
        healthFailures[host] = nil
        redialing.remove(host)
        switch state {
        case .connected:
            downMachines.remove(host)
            backoffs[host, default: Self.makeBackoff()].connected(at: uptime())
            cancelRetry(for: host)
        case .failed:
            downMachines.insert(host)
            scheduleRetry(for: host)
        case .connecting:
            break
        }
        connectionTarget(host, generation, state)
    }

    // MARK: - Retry

    private func scheduleRetry(for host: LeoHostID) {
        cancelRetry(for: host)
        let delay = Duration.nanoseconds(Int64(backoffs[host, default: Self.makeBackoff()].dropped(at: uptime())))
        let sleep = sleep
        pendingRetries[host] = Task { [weak self] in
            do { try await sleep(delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.retryNow(host)
        }
    }

    private static func makeBackoff() -> LeoReconnectBackoff {
        LeoReconnectBackoff(initial: initialRetryDelay, maximum: maximumRetryDelay)
    }

    private func cancelRetry(for host: LeoHostID) {
        pendingRetries.removeValue(forKey: host)?.cancel()
    }

    private func retryNow(_ host: LeoHostID) {
        pendingRetries[host] = nil
        guard !isShutDown, let connection = connections[host], Self.isFailed(connection.state) else { return }
        connection.connect()
    }

    /// Wake, a network change or app activation: the link may have changed
    /// under every machine. Each connected remote gets one `/health` probe
    /// (counted with the redials' probes), and every failed machine tries
    /// again now instead of waiting out its backoff, which keeps counting so
    /// a machine that is still down waits longer next time. This Mac keeps
    /// its own wake liveness check.
    ///
    /// Activation or an unlock, with Leo still active, also means the user is
    /// back: an attempt that started while they were away is cancelled and
    /// started over, with its backoff, and every attempt started now counts
    /// as theirs, however stale the lock state reads. One that started while
    /// they were here is left alone, since its own signature prompt takes and
    /// returns focus. An unlock probes nothing, and says nothing while Leo is
    /// inactive.
    func recover(because trigger: LeoRecoveryTrigger) {
        guard !isShutDown else { return }
        Self.logger.log("recover trigger=\(String(describing: trigger), privacy: .public)")
        // The report arrives a hop after the event, so ask whether Leo is active now.
        let isUserBack = trigger.isUserReturning && attention.isAppActive()
        guard trigger != .unlock || isUserBack else { return }
        for (host, connection) in connections {
            switch connection.state {
            case .connected(let socketPath) where host != .local && trigger != .unlock:
                probeHealth(of: host, generation: connection.generation, socketPath: socketPath)
            case .failed:
                cancelRetry(for: host)
                connection.connect(userPresent: isUserBack ? true : nil)
            case .connecting where isUserBack && !connection.startedWithUserPresent:
                Self.logger.log("restart host=\(host.displayName, privacy: .public) reason=started-while-away")
                reconnect(host)
            case .connected, .connecting:
                break
            }
        }
    }

    private func probeHealth(of host: LeoHostID, generation: Int, socketPath: String) {
        let probe = environment.makeHealthProbe()
        Task { [weak self] in
            let answer = await self?.exclusiveHealthProbe(of: host, generation: generation) { (try? await probe(socketPath)) ?? false }
            guard let answer else { return }
            self?.recordHealth(host, generation: generation, ok: answer)
        }
    }

    /// Runs `probe` as `host`'s one outstanding `/health` check for its
    /// connection `generation`, and returns its answer. Returns nil, without
    /// running it, when another probe of that connection is already out: that
    /// one reports the answer.
    func exclusiveHealthProbe(of host: LeoHostID, generation: Int, _ probe: @Sendable () async -> Bool) async -> Bool? {
        let key = ProbeKey(host: host, generation: generation)
        guard probesInFlight.insert(key).inserted else { return nil }
        defer { probesInFlight.remove(key) }
        return await probe()
    }

    private static func isConnected(_ state: LeoHostConnectionState) -> Bool {
        if case .connected = state { return true }
        return false
    }

    private static func isFailed(_ state: LeoHostConnectionState) -> Bool {
        if case .failed = state { return true }
        return false
    }
}

private extension LeoHostConfiguration {
    func settingEnabled(_ isEnabled: Bool) -> LeoHostConfiguration {
        LeoHostConfiguration(
            id: id, name: name, sshTarget: sshTarget, identityFile: identityFile,
            remoteLeoPath: remoteLeoPath, remoteSocketPath: remoteSocketPath, isEnabled: isEnabled
        )
    }
}
