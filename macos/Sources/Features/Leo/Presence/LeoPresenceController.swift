import Combine
import Foundation
import LeoKit
import OSLog

/// Tells every connected daemon host that this Mac is at the keyboard, so the
/// daemons hold their iOS pushes (see `LeoPresence`). Pure decisions live in
/// LeoKit; this owns the system sources, the timers and the requests.
@MainActor final class LeoPresenceController {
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
    private let client: (LeoHostID) -> (any LeoDaemonClient)?
    private let clientID: UUID
    private let uptime: () -> TimeInterval
    private let sleep: (TimeInterval) async throws -> Void

    private var heartbeat = LeoPresenceHeartbeat()
    private var connected: Set<LeoHostID> = []
    private var isAsleep = false
    /// System notification permission; unknown (so not present) until read.
    private var isAuthorized = false
    private var isStopped = false
    private var hostsSubscription: AnyCancellable?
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
        client: @escaping (LeoHostID) -> (any LeoDaemonClient)?, clientID: UUID,
        uptime: @escaping () -> TimeInterval, sleep: @escaping (TimeInterval) async throws -> Void
    ) {
        self.system = system
        self.isToggleOn = isToggleOn
        self.settings = settings
        self.sleepGate = sleepGate
        self.connectedHosts = connectedHosts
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
                self.connected = hosts
                self.evaluate()
            }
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
            let authorized = await self.settings.isAlertAuthorized()
            guard authorized != self.isAuthorized else { return }
            self.isAuthorized = authorized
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

    private func evaluate() {
        guard !isStopped else { return }
        let inputs = LeoPresenceInputs(
            isToggleOn: isToggleOn() && isAuthorized, isScreenLocked: system.isScreenLocked, isAsleep: isAsleep,
            idleSeconds: system.idleSeconds())
        let now = uptime()
        let commands = heartbeat.step(now: now, isPresent: LeoPresence.isPresent(inputs), connected: connected)
        for command in commands { _ = send(command) }
        scheduleNextEvaluation(inputs: inputs, now: now)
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
            self?.finished(id, host: host, failure: failure)
        }
        inFlight[id] = task
        tails[host] = task
        return task
    }

    private func finished(_ id: UUID, host: LeoHostID, failure: (any Error)?) {
        if let task = inFlight[id], tails[host] == task { tails[host] = nil }
        inFlight[id] = nil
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
}
