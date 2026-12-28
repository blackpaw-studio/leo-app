import Foundation
import OSLog
import LeoKit

/// One machine's connection, for one fixed target: the local daemon socket
/// for This Mac, or an app-owned SSH tunnel for a remote. Editing a remote
/// replaces its whole connection; `LeoMachineRegistry` owns one per machine.
///
/// Every `connect()` takes a new generation, and every async step re-checks
/// it before publishing, so a superseded attempt never publishes and never
/// leaves a second child running. A connection never retries on its own: a
/// dead tunnel publishes `.failed` and the registry decides when to retry.
///
/// Every teardown chains onto one barrier (`retiring`), and a connect
/// attempt awaits that barrier before it launches ssh (the home lookup or the
/// tunnel): a rapid reconnect never has two of this connection's ssh children
/// alive at once. That is not quite "never two signature requests pending".
/// `Process.terminate()` signals ssh's process group, a ProxyJump/ProxyCommand
/// child included, but a proxy child that ignores SIGTERM or leaves the group
/// outlives ssh (SIGKILL reaches ssh alone) and may still be asking. Accepted.
@MainActor final class LeoMachineConnection {
    enum Target: Equatable {
        case local
        case remote(LeoHostConfiguration)

        var host: LeoHostID {
            switch self {
            case .local: .local
            case .remote(let configuration): .remote(configuration.name)
            }
        }

        var configurationID: UUID? {
            if case .remote(let configuration) = self { configuration.id } else { nil }
        }
    }

    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    let target: Target
    private(set) var state: LeoHostConnectionState
    private(set) var generation = 0

    private let environment: LeoMachineConnectionEnvironment
    private let nextGeneration: () -> Int
    private let publishState: (Int, LeoHostConnectionState) -> Void
    /// Whether the user was at Leo when the current attempt started. One
    /// that wasn't may be waiting on a signature prompt nobody was shown.
    private(set) var startedWithUserPresent = true
    private let attention: LeoUserAttention
    /// The current attempt's home lookup, which runs an ssh of its own.
    private var currentLookup: Task<String, Error>?
    private var currentTunnel: (any LeoTunnelProcess)?
    /// The reap record of the newest tunnel launched, filled in (off the main
    /// actor) the moment it launches.
    private var currentOrphan: LeoTunnelOrphanBox?
    private var retiring: Task<Void, Never>?
    private var isShutDown = false

    /// `nextGeneration` hands out the generation for each attempt; the
    /// registry shares one counter across machines, so a machine removed and
    /// added again never reuses a generation. `onState` fires synchronously
    /// for every state change, tagged with the attempt's generation.
    /// `previousTeardown` is the teardown of the connection this one
    /// replaces (an edit, or a remove and re-add): the first attempt waits
    /// for it like any reconnect waits for its own.
    init(
        target: Target,
        environment: LeoMachineConnectionEnvironment,
        previousTeardown: Task<Void, Never>? = nil,
        attention: LeoUserAttention = .system,
        nextGeneration: @escaping () -> Int,
        onState: @escaping (_ generation: Int, _ state: LeoHostConnectionState) -> Void
    ) {
        self.target = target
        self.environment = environment
        self.attention = attention
        retiring = previousTeardown
        self.nextGeneration = nextGeneration
        publishState = onState
        state = .connecting
    }

    var host: LeoHostID { target.host }

    /// Starts a fresh attempt, replacing any in flight. This Mac publishes
    /// `.connected` at once; a remote tears its previous tunnel down (off
    /// the main actor) and then connects. Never blocks the caller.
    /// `userPresent` is true for an attempt the user's own action started
    /// (Reconnect, or coming back to Leo); nil reads the attention state.
    func connect(userPresent: Bool? = nil) {
        guard !isShutDown else { return }
        generation = nextGeneration()
        startedWithUserPresent = userPresent ?? attention.isUserPresent
        let myGeneration = generation
        let barrier = beginTeardown()
        guard case .remote(let configuration) = target else {
            publish(.connected(socketPath: environment.localSocketPath), generation: myGeneration)
            return
        }
        publish(.connecting, generation: myGeneration)
        Task { [weak self] in
            await self?.run(configuration, generation: myGeneration, barrier: barrier)
        }
    }

    /// Retires the connection for good and starts tearing its tunnel down.
    /// The returned barrier resolves once the child is confirmed gone. No
    /// later `connect()` launches anything, and nothing more is published.
    func shutdown() -> Task<Void, Never> {
        isShutDown = true
        return beginTeardown()
    }

    /// The daemon behind this connected attempt stopped answering though
    /// the connection itself is still up: tears the tunnel down (it reaches
    /// nothing) and fails the attempt, so the registry retries it. Ignored
    /// unless connected.
    func daemonStoppedAnswering(reason: String) {
        guard !isShutDown, case .connected = state else { return }
        _ = beginTeardown()
        publish(.failed(message: reason, hint: nil), generation: generation)
    }

    /// Once `shutdown()`'s barrier has resolved the child is confirmed gone,
    /// so its reap record can go too. On a timeout the record stays for the
    /// next launch's reaper; `onExit` clears it whenever the child does exit.
    func clearOrphanRecord() {
        guard let record = currentOrphan?.value else { return }
        environment.orphanStore.clear(matching: record)
    }

    /// Cancels the running attempt and chains its teardown (home lookup and
    /// tunnel) onto any teardown already in flight, returning the new barrier.
    private func beginTeardown() -> Task<Void, Never> {
        let previousTunnel = currentTunnel
        currentTunnel = nil
        let previousLookup = currentLookup
        currentLookup = nil
        previousLookup?.cancel()
        let awaited = retiring
        let barrier = Task.detached(priority: .userInitiated) {
            await awaited?.value
            _ = await previousLookup?.result
            if let previousTunnel { await previousTunnel.terminateOffCooperativePool() }
        }
        retiring = barrier
        return barrier
    }

    private func isCurrent(_ myGeneration: Int) -> Bool {
        generation == myGeneration && !isShutDown
    }

    private func run(_ configuration: LeoHostConfiguration, generation myGeneration: Int, barrier: Task<Void, Never>) async {
        await barrier.value
        guard isCurrent(myGeneration) else { return }

        var launchedTunnel: (any LeoTunnelProcess)?
        do {
            // Detached: the quit hook blocks the main actor until this ends.
            let lookup = Task.detached(priority: .userInitiated) { [environment] in
                try await environment.resolveRemoteSocketPath(for: configuration)
            }
            currentLookup = lookup
            let remoteSocketPath = try await lookup.value
            let localPath = try environment.prepareTunnelSocketPath(for: configuration)
            // A newer connect() or shutdown() may have run while the work
            // above was in flight: check again before building a tunnel.
            guard isCurrent(myGeneration) else { return }
            let arguments = try LeoSSHCommand(configuration: configuration).tunnelArguments(
                localSocketPath: localPath,
                remoteSocketPath: remoteSocketPath,
                controlPath: environment.multiplexingControlPath(for: configuration)
            )
            let tunnel = environment.makeTunnel(LeoTunnelLaunch(
                host: host,
                executable: environment.sshExecutable,
                arguments: arguments,
                localSocketPath: localPath,
                healthProbe: environment.makeHealthProbe()
            ))
            launchedTunnel = tunnel
            let orphan = observe(tunnel, localPath: localPath, generation: myGeneration, configuration: configuration)
            currentTunnel = tunnel
            currentOrphan = orphan

            try await tunnel.start()

            // Superseded while `start()` ran, or already exited (and
            // published `.failed`) in the window before this line: a stale or
            // dead tunnel never overwrites that with `.connected`.
            guard isCurrent(myGeneration), currentTunnel === tunnel, !tunnel.hasExited else {
                if let record = orphan.value { environment.orphanStore.clear(matching: record) }
                await tunnel.terminateOffCooperativePool()
                return
            }
            publish(.connected(socketPath: localPath), generation: myGeneration)
        } catch {
            Self.logger.error("connect failed host=\(configuration.name, privacy: .public) error=\(String(describing: error), privacy: .public)")
            if let launchedTunnel, currentTunnel === launchedTunnel { currentTunnel = nil }
            // The tunnel's `onExit` may already have reported this attempt.
            guard isCurrent(myGeneration), !Self.isFailed(state) else { return }
            let (message, hint) = Self.describe(error, configuration: configuration)
            publish(.failed(message: message, hint: hint), generation: myGeneration)
        }
    }

    /// Records the tunnel for the launch-time reaper as soon as it launches
    /// (before any readiness probing, so a crash mid-probe still leaves an
    /// accurate record), and clears that record when it exits.
    private func observe(
        _ tunnel: any LeoTunnelProcess, localPath: String, generation myGeneration: Int, configuration: LeoHostConfiguration
    ) -> LeoTunnelOrphanBox {
        let orphan = LeoTunnelOrphanBox()
        let orphanStore = environment.orphanStore
        tunnel.onLaunch = { pid, startTime in
            let record = LeoTunnelOrphanRecord(pid: pid, startTime: startTime, socketPath: localPath)
            orphan.value = record
            orphanStore.record(record)
        }
        // `[weak tunnel]`: the closure is stored on the tunnel itself, so a
        // strong capture would keep it (and its `Process`) alive forever.
        tunnel.onExit = { [weak self, weak tunnel] exit in
            if let record = orphan.value { orphanStore.clear(matching: record) }
            Task { @MainActor in
                guard let tunnel else { return }
                self?.handleExit(exit, generation: myGeneration, tunnel: tunnel, configuration: configuration)
            }
        }
        return orphan
    }

    /// Publishes `.failed` only if the exiting tunnel is still this
    /// connection's current one.
    private func handleExit(_ exit: LeoTunnelExit, generation myGeneration: Int, tunnel: any LeoTunnelProcess, configuration: LeoHostConfiguration) {
        guard isCurrent(myGeneration), currentTunnel === tunnel else { return }
        currentTunnel = nil
        let message = exit.stderrTail.isEmpty ? "ssh exited (\(exit.status))" : exit.stderrTail
        Self.logger.log("rebuild host=\(self.host.displayName, privacy: .public) reason=ssh-exit status=\(exit.status)")
        publish(.failed(message: message, hint: Self.hint(forStderr: exit.stderrTail, target: configuration.sshTarget)), generation: myGeneration)
    }

    private func publish(_ newState: LeoHostConnectionState, generation: Int) {
        state = newState
        Self.logger.log("publish host=\(self.host.displayName, privacy: .public) generation=\(generation) state=\(String(describing: newState), privacy: .public)")
        publishState(generation, newState)
    }

    private static func isFailed(_ state: LeoHostConnectionState) -> Bool {
        if case .failed = state { return true }
        return false
    }

    private static func describe(_ error: Error, configuration: LeoHostConfiguration) -> (message: String, hint: String?) {
        let stderrTail: String
        switch error as? LeoTunnelError {
        case .launchFailed(let message)?:
            stderrTail = message
        case .exitedBeforeReady(_, let tail)?, .notReady(let tail)?:
            stderrTail = tail
        case nil:
            stderrTail = error.localizedDescription
        }
        let message = stderrTail.isEmpty ? String(describing: error) : stderrTail
        return (message, hint(forStderr: stderrTail, target: configuration.sshTarget))
    }

    private static func hint(forStderr stderr: String, target: String) -> String? {
        if stderr.contains("Host key verification failed") {
            return "Run `ssh \(target)` once in a terminal to accept the host key"
        }
        if stderr.contains("Permission denied") {
            return "ssh needs a key or agent in BatchMode; try `ssh \(target)` in a terminal"
        }
        return nil
    }
}
