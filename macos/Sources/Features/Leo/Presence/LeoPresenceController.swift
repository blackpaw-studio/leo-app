import Combine
import Foundation
import LeoKit
import OSLog

/// Tells every connected daemon host that this Mac is at the keyboard, so the
/// daemons hold their iOS pushes (see `LeoPresence`). Pure decisions live in
/// LeoKit; this owns the system sources, the timers and the requests.
@MainActor final class LeoPresenceController: ObservableObject {
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")
    /// How long quit waits for the DELETEs.
    static let relinquishBound: TimeInterval = 1
    /// How long going to sleep waits for the DELETEs before it lets the system go.
    static let sleepHoldBound: TimeInterval = 1

    private let system: any LeoPresenceSystem
    private let isToggleOn: () -> Bool
    private let settings: any LeoNotificationSettingsSource
    private let sleepGate: (any LeoSleepGating)?
    private let connectedHosts: AnyPublisher<Set<LeoHostID>, Never>
    /// A host got a new client (reconnect, restart): its daemon may be another version now.
    private let reboundHosts: AnyPublisher<LeoHostID, Never>
    private let client: (LeoHostID) -> (any LeoDaemonClient)?
    private let clientID: UUID
    private let uptime: () -> TimeInterval
    private let sleep: (TimeInterval) async throws -> Void

    /// Why phone pushes are or aren't being held, for the Notifications pane.
    @Published private(set) var status = LeoPresenceStatus.initial

    private var heartbeat = LeoPresenceHeartbeat()
    private var connected: Set<LeoHostID> = []
    private var isAsleep = false
    /// System notification permission; unknown (so not present) until read.
    private var permission = LeoAlertPermission.notAsked
    private var isStopped = false
    /// Hosts whose last PUT succeeded (and no DELETE has gone out since).
    private var claimed: Set<LeoHostID> = []
    /// Hosts whose daemon answered a presence request with "no such route".
    private var unsupported: Set<LeoHostID> = []
    /// Hosts whose last probe failed for a reason that says nothing about the daemon (a dropped tunnel).
    private var probeFailed: Set<LeoHostID> = []
    /// Hosts with a probe on the wire, so a burst of activations asks each once.
    private var probing: Set<LeoHostID> = []
    private var hostsSubscription: AnyCancellable?
    private var reboundSubscription: AnyCancellable?
    private var systemObservation: AnyObject?
    private var scheduled: Task<Void, Never>?
    private var inFlight: [UUID: Task<Void, Never>] = [:]
    /// The last request sent to each host. The next one waits for it, so a
    /// DELETE can't overtake a PUT still on its way.
    private var tails: [LeoHostID: Task<Void, Never>] = [:]
    /// Hosts whose last failure was already logged; cleared by a success.
    private var loggedFailures: Set<LeoHostID> = []

    init(
        system: any LeoPresenceSystem, isToggleOn: @escaping () -> Bool, settings: any LeoNotificationSettingsSource,
        sleepGate: (any LeoSleepGating)? = nil,
        connectedHosts: AnyPublisher<Set<LeoHostID>, Never>,
        reboundHosts: AnyPublisher<LeoHostID, Never> = Empty().eraseToAnyPublisher(),
        client: @escaping (LeoHostID) -> (any LeoDaemonClient)?, clientID: UUID,
        uptime: @escaping () -> TimeInterval, sleep: @escaping (TimeInterval) async throws -> Void
    ) {
        self.system = system
        self.isToggleOn = isToggleOn
        self.settings = settings
        self.sleepGate = sleepGate
        self.connectedHosts = connectedHosts
        self.reboundHosts = reboundHosts
        self.client = client
        self.clientID = clientID
        self.uptime = uptime
        self.sleep = sleep
    }

    func start() {
        guard hostsSubscription == nil else { return }
        systemObservation = system.observe { [weak self] event in self?.handle(event) }
        hostsSubscription = connectedHosts.sink { [weak self] hosts in
            // The publisher fires inside the registry's state change, before
            // the clients are bound: evaluate on the next main-actor turn.
            Task { @MainActor in
                guard let self else { return }
                self.hostsChanged(hosts)
            }
        }
        reboundSubscription = reboundHosts.sink { [weak self] host in
            guard let self, self.connected.contains(host) else { return }
            self.probe(host)
        }
        sleepGate?.start { [weak self] acknowledge in
            // Off the main thread: hop over, withdraw, then let the system sleep.
            Task { @MainActor in
                await self?.withdrawForSleep()
                acknowledge()
            }
        }
        evaluate()
        refreshAuthorization()
    }

    /// New hosts are probed for presence support at once: with alerts off or
    /// the Mac away no PUT goes out, and the pane still has to say whether the
    /// daemon is too old. A host that left forgets what was learned about it.
    private func hostsChanged(_ hosts: Set<LeoHostID>) {
        let arrived = hosts.subtracting(connected)
        connected = hosts
        claimed.formIntersection(hosts)
        unsupported.formIntersection(hosts)
        probeFailed.formIntersection(hosts)
        for host in arrived { probe(host) }
        evaluate()
    }

    /// The app became active or the Notifications pane opened: ask again the
    /// hosts last seen as too old (they may have been updated since) or whose
    /// probe never got an answer. Hosts known to support presence are left alone.
    func reprobe() {
        for host in unsupported.union(probeFailed) where connected.contains(host) && !probing.contains(host) { probe(host) }
    }

    private func probe(_ host: LeoHostID) {
        guard let daemon = client(host) else { return }
        probing.insert(host)
        let id = UUID()
        let task = Task { [weak self] in
            var failure: (any Error)?
            do { try await daemon.probePresence() } catch { failure = error }
            self?.probed(id, host: host, failure: failure)
        }
        inFlight[id] = task
    }

    private func probed(_ id: UUID, host: LeoHostID, failure: (any Error)?) {
        inFlight[id] = nil
        probing.remove(host)
        guard connected.contains(host) else { return }
        if failure as? LeoPresenceError == .unsupported {
            unsupported.insert(host)
            probeFailed.remove(host)
        } else if failure == nil {
            unsupported.remove(host)
            probeFailed.remove(host)
        } else {
            probeFailed.insert(host)
        }
        publishStatus()
    }

    /// The system is about to sleep: sends the DELETEs now and waits for them
    /// (at most `sleepHoldBound`), because after sleep begins the network is
    /// gone and the host would keep this Mac "present" for the rest of the TTL.
    private func withdrawForSleep() async {
        guard !isStopped else { return }
        isAsleep = true
        evaluate()
        await Self.wait(for: Array(inFlight.values), upTo: Self.sleepHoldBound)
    }

    private nonisolated static func wait(for tasks: [Task<Void, Never>], upTo bound: TimeInterval) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for task in tasks { await task.value } }
            group.addTask { try? await Task.sleep(for: .seconds(bound)) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Re-reads the system's notification permission (at launch and whenever
    /// the app becomes active, where Settings changes show up), then evaluates.
    func refreshAuthorization() {
        Task { @MainActor [weak self] in
            guard let self, !self.isStopped else { return }
            let permission = await self.settings.alertPermission()
            guard permission != self.permission else { return }
            self.permission = permission
            self.evaluate()
        }
    }

    /// Agents ▸ Agent Notifications turned on or off.
    func toggleChanged() { evaluate() }

    /// Quit: withdraws presence from every host, waiting at most
    /// `relinquishBound`. TTL expiry covers whatever this misses.
    func relinquish() async { await relinquishWork().value }

    /// Stops presence and starts the DELETEs. The returned task does not need
    /// the main actor, so the quit path can block the main thread on it before
    /// it tears the tunnels down.
    func relinquishWork() -> Task<Void, Never> {
        isStopped = true
        scheduled?.cancel()
        let commands = heartbeat.step(now: uptime(), isPresent: false, connected: connected)
        let clientID = clientID
        let targets: [(pending: Task<Void, Never>?, daemon: any LeoDaemonClient)] = commands.compactMap { command in
            guard case .delete(let host) = command, let daemon = client(host) else { return nil }
            return (tails[host], daemon)
        }
        return Task.detached {
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    await withTaskGroup(of: Void.self) { deletes in
                        for target in targets {
                            deletes.addTask {
                                await target.pending?.value
                                try? await target.daemon.deletePresence(clientID: clientID)
                            }
                        }
                    }
                }
                group.addTask { try? await Task.sleep(for: .seconds(Self.relinquishBound)) }
                await group.next()
                group.cancelAll()
            }
        }
    }

    /// Waits for the requests sent so far. Tests use it to observe them.
    func drain() async {
        for task in Array(inFlight.values) { await task.value }
    }

    // MARK: Evaluation

    private func handle(_ event: LeoPresenceSystemEvent) {
        switch event {
        case .willSleep: isAsleep = true
        case .didWake: isAsleep = false
        case .locked, .unlocked: break
        }
        evaluate()
    }

    private func currentInputs() -> LeoPresenceInputs {
        LeoPresenceInputs(
            isToggleOn: isToggleOn() && permission == .allowed, isScreenLocked: system.isScreenLocked, isAsleep: isAsleep,
            idleSeconds: system.idleSeconds())
    }

    private func publishStatus() {
        let next = LeoPresenceStatus(
            isToggleOn: isToggleOn(), permission: permission,
            isAway: isToggleOn() && permission == .allowed && !LeoPresence.isPresent(currentInputs()),
            connected: Array(connected), claimed: claimed, unsupported: unsupported)
        if next != status { status = next }
    }

    private func evaluate() {
        guard !isStopped else { return }
        let inputs = currentInputs()
        let now = uptime()
        let commands = heartbeat.step(now: now, isPresent: LeoPresence.isPresent(inputs), connected: connected)
        for command in commands { _ = send(command) }
        scheduleNextEvaluation(inputs: inputs, now: now)
        publishStatus()
    }

    private func scheduleNextEvaluation(inputs: LeoPresenceInputs, now: TimeInterval) {
        scheduled?.cancel()
        let delays = [heartbeat.nextDeadline.map { max($0 - now, 0) }, LeoPresence.nextCheck(inputs: inputs)].compactMap { $0 }
        guard let delay = delays.min() else { return }
        let wait = sleep
        scheduled = Task { [weak self] in
            do { try await wait(delay) } catch { return }
            self?.evaluate()
        }
    }

    // MARK: Requests

    @discardableResult
    private func send(_ command: LeoPresenceCommand) -> Task<Void, Never> {
        let host: LeoHostID
        switch command {
        case .put(let target), .delete(let target): host = target
        }
        let id = UUID()
        let clientID = clientID
        let daemon = client(host)
        let previous = tails[host]
        let task = Task { [weak self] in
            await previous?.value
            var failure: (any Error)?
            do {
                switch command {
                case .put: try await daemon?.putPresence(clientID: clientID, ttl: LeoPresencePolicy.ttl)
                case .delete: try await daemon?.deletePresence(clientID: clientID)
                }
            } catch {
                failure = error
            }
            self?.finished(id, host: host, command: command, failure: failure)
        }
        inFlight[id] = task
        tails[host] = task
        return task
    }

    private func finished(_ id: UUID, host: LeoHostID, command: LeoPresenceCommand, failure: (any Error)?) {
        if let task = inFlight[id], tails[host] == task { tails[host] = nil }
        inFlight[id] = nil
        recordOutcome(host: host, command: command, failure: failure)
        guard let failure else {
            loggedFailures.remove(host)
            return
        }
        guard loggedFailures.insert(host).inserted else { return }
        if failure as? LeoPresenceError == .unsupported {
            Self.logger.info("presence: \(host.displayName, privacy: .public) has no presence routes (older daemon)")
        } else {
            Self.logger.error("presence: \(host.displayName, privacy: .public) failed: \(failure.localizedDescription, privacy: .public)")
        }
    }

    /// A PUT that landed claims the host; a DELETE, or any failure, releases it.
    private func recordOutcome(host: LeoHostID, command: LeoPresenceCommand, failure: (any Error)?) {
        guard connected.contains(host) else { return }
        if case .put = command, failure == nil {
            claimed.insert(host)
            unsupported.remove(host)
        } else {
            claimed.remove(host)
        }
        if failure as? LeoPresenceError == .unsupported { unsupported.insert(host) }
        publishStatus()
    }
}
