import Foundation
import LeoKit

/// A connected machine's daemon client, activity stream and Leo Chat client.
/// `chat` has no default: a missing production client must not compile
/// silently, or that machine's chat would sit at "isn't connected".
struct LeoMachineDaemon: Sendable {
    let daemon: any LeoDaemonClient
    let activitySource: LeoSidebarActivitySource
    let chat: any LeoChatClient
    /// Asks the machine's daemon, over the same tunnel its stream uses,
    /// whether `/health` still answers. Set only for a tunnelled machine
    /// with an event stream: its stream blips are redialed (see
    /// `LeoStreamRedialer`) instead of failing the machine.
    let streamHealthProbe: (@Sendable () async -> Bool)?
    /// The activity source is an event stream, which says hello on every
    /// subscribe and so reseeds Leo Chat itself.
    let hasEventStream: Bool

    init(
        daemon: any LeoDaemonClient, activitySource: LeoSidebarActivitySource, chat: any LeoChatClient,
        streamHealthProbe: (@Sendable () async -> Bool)? = nil, hasEventStream: Bool = false
    ) {
        self.daemon = daemon
        self.activitySource = activitySource
        self.chat = chat
        self.streamHealthProbe = streamHealthProbe
        self.hasEventStream = hasEventStream
    }
}

/// Builds a remote machine's `LeoMachineDaemon` for its forwarded socket.
typealias LeoRemoteDaemonFactory = @Sendable (_ host: LeoHostID, _ socketPath: String) async -> LeoMachineDaemon

/// Every machine connects on its own: its state transitions reach only its
/// own feed, client and Chat client. Leo Chat follows each agent's machine:
/// a machine's chat binds when it connects and unbinds when it drops.
extension LeoRuntime {
    /// Agents ▸ Machines… and a remote header's Edit Machine…: the machine's
    /// overview (the remembered machine's when `host` is nil).
    func presentMachinesSettings(selecting host: LeoHostID? = nil) {
        settingsWindow.show(.machines(host))
    }

    /// App menu ▸ Settings… (B-397): opens the Leo Settings window as it was.
    func presentSettings() {
        settingsWindow.show(.settings)
    }

    /// Edit Appearance Rules…: `host`'s Appearance pane.
    func presentAppearanceRules(for host: LeoHostID) {
        settingsWindow.show(.appearance(host))
    }

    /// The registry's machines changed (launch, or Settings saved). The
    /// model learns them before their feeds can deliver; a machine that
    /// left, or was disabled, loses its feed and client.
    func machinesChanged(_ all: [LeoHostID]) {
        let shown = all.filter { host in
            host == .local || (feedsRemoteMachines && machines.configuration(for: host)?.isEnabled != false)
        }
        let gone = feeds.hosts.filter { !shown.contains($0) }
        model.setMachines(shown)
        feeds.setMachines(shown)
        statsPoller.setMachines(shown)
        gone.forEach { host in
            clients.unbind(host)
            chatMachineDisconnected(host)
            agentBrowsers.machineRemoved(host)
            forgetPairing(of: host)
            // Its agents' drawer shells are ssh sessions into it.
            registry.sessions.forEach { $0.drawerEnvironment?.pool.closeAll(on: host) }
        }
        refreshHistories()
    }

    /// A removed machine's token and daemon id go with it. Nothing is revoked on the daemon.
    private func forgetPairing(of host: LeoHostID) {
        guard host != .local else { return }
        let pairing = pairing
        Task { await pairing.forget(host: host) }
    }

    /// A machine connected, failed, was disabled or came back: the spawn
    /// sheet's Machine field reads these off the model, for the machines it
    /// shows.
    func machineStatusesChanged(_ statuses: [LeoHostID: LeoMachineStatus]) {
        model.setMachineStatuses(feedsRemoteMachines ? statuses : statuses.filter { $0.key == .local })
    }

    /// A machine's feed dropped while the registry still held its
    /// connection up (the daemon died behind a live tunnel): the registry
    /// fails it into its retry backoff.
    func feedSnapshotLanded(_ snapshot: LeoSidebarSnapshot, for host: LeoHostID) {
        guard !isShutDown else { return }
        #if DEBUG
        if LeoForcedDisconnectFixture.isForced(snapshot.connectivity) { return }
        #endif
        switch daemonLoss.observe(snapshot, for: host) {
        case .stoppedAnswering(let reason)?: machines.daemonStoppedAnswering(host, reason: reason)
        case .answered?, nil: break
        }
    }

    /// Applies one machine's connection-state transition to its feed (and,
    /// once connected, to its client). `.connecting`/`.failed` carry no
    /// async work of their own and are forwarded at once; `.connected`
    /// needs that machine's daemon client built first (see
    /// `applyConnected`). A machine that isn't shown is left alone.
    func applyConnection(host: LeoHostID, generation: Int, state: LeoHostConnectionState) {
        guard !isShutDown, feeds.contains(host) else { return }
        let sequence = connectionSequences[host, default: 0] + 1
        connectionSequences[host] = sequence
        switch state {
        case .connecting:
            chatMachineDisconnected(host)
            agentBrowsers.machineDisconnected(host)
            feeds.updateConnection(host: host, generation: generation, phase: .connecting)
            statsPoller.reconcile()
        case .failed(let message, _):
            chatMachineDisconnected(host)
            agentBrowsers.machineDisconnected(host)
            feeds.updateConnection(host: host, generation: generation, phase: .failed(message: message))
            statsPoller.reconcile()
        case .connected(let socketPath):
            Task { [weak self] in
                await self?.applyConnected(host: host, generation: generation, socketPath: socketPath, sequence: sequence)
            }
        }
    }

    /// Builds `host`'s client -- This Mac's precomputed one, or a fresh
    /// per-socket client (with its own flavor detection) for a remote
    /// machine -- and only then binds it to the machine's client, actions
    /// and feed. Guarded by `host`'s connection sequence, captured BEFORE
    /// the only `await` in this path: if ANY newer transition for that
    /// machine (connecting, connected or failed -- not just a generation
    /// change) has since been seen, this stale result is dropped.
    private func applyConnected(host: LeoHostID, generation: Int, socketPath: String, sequence: Int) async {
        let connected = host == .local
            ? LeoMachineDaemon(daemon: localDaemon, activitySource: localActivitySource, chat: localChatClient)
            : await remoteDaemon(host, socketPath)
        guard !isShutDown, connectionSequences[host] == sequence,
              generation == machines.generation(for: host) else { return }
        pairingSockets.set(socketPath, for: host)
        await bindPairing(host)
        clients.bind(connected.daemon, host: host, generation: generation)
        actions.hostConnected(host)
        chatMachineConnected(host, connected.chat, hasEventStream: connected.hasEventStream)
        agentBrowsers.machineConnected(host, socketPath: socketPath)
        feeds.updateConnection(
            host: host, generation: generation,
            phase: .connected(daemon: connected.daemon, activitySource: redialingSource(for: connected, host: host, generation: generation))
        )
        statsPoller.reconcile()
    }

    /// A remote machine's activity source, wrapped so its stream blips are
    /// redialed over the tunnel that is still up: the feed never sees the
    /// drop, and the registry hears every `/health` answer (three misses in
    /// a row rebuild the tunnel) and when the redial is taking long enough
    /// to show. Tagged with this connection's `generation`, so a late answer
    /// for a replaced connection counts for nothing.
    private func redialingSource(for machine: LeoMachineDaemon, host: LeoHostID, generation: Int) -> LeoSidebarActivitySource {
        guard let probeHealth = machine.streamHealthProbe else { return machine.activitySource }
        let redialer = LeoStreamRedialer(
            host: host,
            subscribe: machine.activitySource.events,
            probeHealth: { [weak self] in
                guard let machines = await self?.machines else { return nil }
                return await machines.exclusiveHealthProbe(of: host, generation: generation, probeHealth)
            },
            sleep: streamRedialSleep,
            now: { DispatchTime.now().uptimeNanoseconds },
            onHealth: { [weak self] isHealthy in
                Task { @MainActor in self?.machines.recordHealth(host, generation: generation, ok: isHealthy) }
            },
            onRedialing: { [weak self] isRedialing in
                Task { @MainActor in self?.machines.setRedialing(host, generation: generation, isRedialing: isRedialing) }
            }
        )
        return LeoSidebarActivitySource(events: { redialer.events() }, observedState: machine.activitySource.fetchState)
    }

    /// `host`'s daemon is up: its chat and unread counts bind to its client.
    /// A remote machine with an event stream is reseeded by that stream's
    /// first hello (a new connection has no history, so the feed's chat gate
    /// lets it through). This Mac and a machine without a stream get a
    /// synthetic resync through the chat relay (in order with the machine's
    /// live events) that seeds their counts and reloads the shown thread if
    /// it lives there.
    private func chatMachineConnected(_ host: LeoHostID, _ client: any LeoChatClient, hasEventStream: Bool) {
        unread.bind(client, host: host)
        chat.bind(client, host: host)
        inbox.bind(client, host: host)
        daemonReadiness.value.insert(host)
        guard !hasEventStream else { return }
        chatRelay.send(LeoChatFeedDelivery(host: host, signal: .resync))
    }

    /// `host`'s daemon is gone (connecting again, failed, or removed): its
    /// unread counts clear and a thread shown from it reads "isn't connected".
    private func chatMachineDisconnected(_ host: LeoHostID) {
        unread.unbind(host)
        chat.unbind(host)
        inbox.unbind(host)
        daemonReadiness.value.remove(host)
        pairingSockets.clear(host)
        // Withdrawn at once and synchronously: nothing started after this carries the token.
        pairing.unbind(host)
    }

    /// `host` is up: its token is offered again only when it was paired over
    /// this same connection (see `LeoPairingConnection`); a machine whose SSH
    /// target or socket changed loses it first.
    private func bindPairing(_ host: LeoHostID) async {
        guard let connection = LeoPairingConnection.fingerprint(
            for: host, configuration: machines.configuration(for: host), localSocketPath: LeoLocalDaemon.socketPath
        ) else { return }
        await pairing.bind(host, to: connection)
    }

    /// The production `LeoRemoteDaemonFactory`: a socket client over the
    /// machine's tunnel, with SSE activity when its daemon has the socket
    /// event stream. `probe` detects the flavor.
    nonisolated static func tunnelledDaemon(probe: any LeoDaemonTransport, pairing: LeoDevicePairingCoordinator? = nil) -> LeoRemoteDaemonFactory {
        { host, socketPath in
            let tunnelTransport = LeoTunnelSocketTransport(base: LeoUnixSocketTransport())
            let daemon = LeoSocketDaemonClient(socketPath: socketPath, transport: tunnelTransport)
            let flavor = await LeoSocketDaemonClient.detectFlavor(socketPath: socketPath, transport: probe)
            let hasEventStream = flavor == .socketEvents
            let activity = flavor == .socketEvents
                ? LeoSidebarActivitySource(
                    events: { await LeoSocketActivityClient(socketPath: socketPath, transport: tunnelTransport).events() },
                    observedState: { try await LeoSocketActivityClient(socketPath: socketPath, transport: tunnelTransport).fetchState() }
                  )
                : LeoSidebarActivitySource(events: { AsyncStream { $0.finish() } }, fetchState: { [] })
            let chat = LeoChatPaneModel.makeClient(socketPath: socketPath, transport: tunnelTransport, bearer: pairing?.bearer(for: host))
            let health: @Sendable () async -> Bool = {
                let request = LeoHTTPRequest(method: "GET", path: "/health")
                let response = try? await tunnelTransport.send(request, socketPath: socketPath, timeout: LeoConnectionTimeouts.health)
                return response?.status == 200
            }
            return LeoMachineDaemon(
                daemon: daemon, activitySource: activity, chat: chat,
                streamHealthProbe: hasEventStream ? health : nil, hasEventStream: hasEventStream
            )
        }
    }
}
