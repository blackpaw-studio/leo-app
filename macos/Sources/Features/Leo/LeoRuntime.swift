import AppKit
import Combine
import Foundation
import GhosttyKit
import OSLog
import LeoKit

@MainActor final class LeoRuntime {
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    let model: LeoSidebarModel
    /// Where `leo://plugin/install` links go; nil in a runtime that took no link handler (tests).
    private(set) var pluginLinks: LeoPluginInstallLinkRouter?
    /// The plugin platform; built by `start()`, so a runtime that is never
    /// started (tests) touches no plugin files.
    private(set) var plugins: LeoPluginSystem?
    /// What the sidebar, the menus and the row panes read the plugin system
    /// through; exists from launch and attaches once `plugins` starts.
    let pluginSurfaces: LeoPluginSurfaces
    /// The agent pane's built-in tabs' switches, shared by every window's pane and Settings.
    let builtInPanes: LeoBuiltInPaneSettings
    /// "Live terminal in chat": one choice shared by every window's chat and Settings.
    let liveTerminalInChat: LeoLiveTerminalInChatSetting
    /// Where Browser and Files dock, shared by every window (B-439).
    let paneDock: LeoPaneDockStore
    /// The IDE layout (1a dock / 1b split), shared by every window.
    let ideLayout: LeoIDELayoutStore
    private var drawerSwitchSubscription: AnyCancellable?
    let registry: LeoWindowSessionRegistry
    let actions: LeoAgentActions
    /// The prompt box and Interrupt / Compact / Clear (B-262), each call
    /// on the row's own machine's daemon, like `actions`.
    let control: LeoAgentControlModel
    /// Leo Chat for the selected agent, on the agent's own machine: each
    /// machine's chat client binds when it connects and unbinds when it
    /// drops (`LeoRuntime+Machines`). Fed every machine's `chat.*` events,
    /// in that machine's stream order, by `chatRelay`.
    let chat: LeoChatPaneModel
    /// Unread agent messages per agent on every connected machine, behind the
    /// sidebar and Chat-switch badges; fed by `chatRelay` before `chat` sees
    /// a delivery, so agents that aren't shown count too.
    let unread: LeoChatUnreadStore
    /// The Needs-you inbox: open asks from every machine, the shared seen
    /// state, and answers; fed by `chatRelay` and by the sidebar's rows.
    let inbox: LeoInboxModel
    private var inboxSubscription: AnyCancellable?
    /// This Mac's chat client; a remote machine's arrives with its connection.
    let localChatClient: any LeoChatClient
    /// This Mac's operator pairing with each daemon, for answering a denied-action card.
    let pairing: LeoDevicePairingCoordinator
    let pairingSockets = LeoPairingSocketBook()
    let chatRelay: LeoOrderedRelay<LeoChatFeedDelivery>
    /// Windows open Chat for a selected agent with unread messages: on a
    /// selection change, and when a seed lands after one.
    private var unreadOpenSubscriptions: Set<AnyCancellable> = []
    private var moveForceOffers: AnyCancellable?
    private var moveNotices: AnyCancellable?
    #if DEBUG
    private var moveFixture: LeoMoveFixture?
    #endif
    /// Every configured machine, connected at once (This Mac first).
    let machines: LeoMachineRegistry
    /// The managed daemon's state and actions, for Settings ▸ This Mac.
    let managedFeed = LeoManagedDaemonFeed()
    /// Which machines have `rg`, learned once per machine for every window's searches.
    let ripgrepAvailability = LeoRipgrepAvailability()
    /// Agents ▸ Machines…: the Leo Settings window. ⌘, stays the Ghostty config.
    private(set) lazy var settingsWindow = LeoSettingsWindowController(
        managedFeed: managedFeed, registry: machines, clients: clients, defaults: defaults,
        agentBrowser: agentBrowsers.setting, agents: { [model] host in model.snapshot(for: host)?.rows ?? [] },
        sections: { [model, clients] host in
            LeoSectionRulesSource(
                names: { model.layouts[host]?.sections.map(\.name) ?? [] },
                apply: {
                    guard let client = clients.daemon(for: host) as? any LeoSectionLayoutClient else {
                        throw LeoDaemonError.hostUnavailable("This machine can't apply section rules.")
                    }
                    return try await client.applySectionRules()
                }
            )
        },
        plugins: { [weak self] in self?.plugins }, builtInPanes: builtInPanes,
        liveTerminal: liveTerminalInChat, notifications: notificationsSettings, pairing: pairing
    )
    /// Backs Settings ▸ Notifications; What's New reuses its System Settings link.
    private(set) lazy var notificationsSettings = LeoNotificationsSettingsModel(
        attention: attentionNotifications, status: presence.$status.eraseToAnyPublisher(),
        refreshPermission: { [presence] in presence.refreshAuthorization() },
        reprobe: { [presence] in presence.reprobe() },
        openURL: { NSWorkspace.shared.open($0) }, bundleIdentifier: Bundle.main.bundleIdentifier
    )
    /// Each machine's daemon client, handed to actions and control per row.
    let clients: LeoRegistryMachineClients
    /// Agents ▸ Agent Notifications… policy for background transitions.
    let attentionNotifications: LeoAttentionController
    /// Alerts that are toasts while Leo is in front (the overlay host shows them).
    let toasts: LeoToastCenter
    /// Routes attention and chat alerts to a toast, a banner or nothing.
    let alerts: LeoAlertCoordinator
    /// Tells every connected daemon this Mac is at the keyboard, so iOS pushes are held.
    let presence: LeoPresenceController
    /// Keeps the toasts in the key Leo window.
    let toastOverlay: LeoToastOverlayHost
    /// Notifications for agent tasks that finish; same opt-in.
    let progressNotifier: LeoProgressNotifier
    /// Agents' browsers, and each machine's client tools that drive them.
    let agentBrowsers: LeoAgentBrowserRuntime
    /// One sidebar feed per shown machine.
    let feeds: LeoMachineFeeds
    /// Whether remote machines are fed (and so shown): every one, unless a
    /// caller keeps them off.
    nonisolated static let feedsRemoteMachinesByDefault = true
    let feedsRemoteMachines: Bool
    private var machinesSubscription: AnyCancellable?
    private var machineStatusesSubscription: AnyCancellable?
    /// Every close of a tab, window or the app with unsaved editor edits
    /// asks through this first (B-004).
    let unsavedEditors = LeoUnsavedEditorsGate()
    /// The start screen's shortcut tooltips, read off the live menu each
    /// time AppDelegate syncs its shortcuts from the config (B-080).
    let shortcutHints = LeoShortcutHints()
    /// Focus identity into `feeds`, delivered in order (see
    /// `focusedAgentChanged`).
    let focusedAgentRelay: LeoOrderedRelay<LeoAgentRow.ID?>
    private let cli: LeoCLI
    private let defaults: UserDefaults
    let attachCoordinator: LeoAttachCoordinator
    /// The Ghostty side of attaching, for what only it can answer (hidden
    /// shells' processes, B-057).
    private let attachHost: GhosttyAttachContentHost
    let newSurfaceRouter: LeoNewSurfaceRouter
    private let picker: LeoWindowPickerRouter
    private let requestConfigStore: LeoRequestConfigStore
    private let orphanStore: LeoTunnelOrphanStore
    let localDaemon: any LeoDaemonClient
    let localActivitySource: LeoSidebarActivitySource
    /// Builds a remote machine's client once its tunnel is up.
    let remoteDaemon: LeoRemoteDaemonFactory
    /// How a remote machine's stream redials wait between attempts.
    let streamRedialSleep: @Sendable (Duration) async throws -> Void
    /// Test boundary for direct file-drop routing tests. Production resolves
    /// attachment context and host access from the runtime itself.
    let terminalFileDropDependencies: LeoTerminalFileDropDependencies?
    var terminalFileDropQueues: [UUID: LeoTerminalFileDropQueue] = [:]
    /// The Changes reviews open in any window, shared by the windows on one agent.
    let reviewSessions = LeoReviewSessions()
    /// Where review drafts are kept (a test points it at a scratch folder).
    var reviewDrafts = LeoReviewDraftStore.live(bundleID: Bundle.main.bundleIdentifier ?? "studio.blackpaw.leo.macos")
    /// The machines whose daemon is connected with its clients bound: what a review's send needs
    /// (set when a connection binds, cleared when it drops).
    let daemonReadiness = CurrentValueSubject<Set<LeoHostID>, Never>([])
    /// Saves editor documents whose save waited for a machine once it reconnects, for every window.
    private(set) lazy var pendingSaves = LeoPendingSaveCoordinator(
        connectedHosts: LeoPendingSaveCoordinator.connectedHostsFeed(machines.connectionStates))
    /// The remote machines that can't be reached now, with when each was last seen: failed ones, and
    /// ones that were connected and are not any more (dropped, reconnecting or turned off). A machine
    /// still on its first connection is not an outage. This Mac never is.
    var hostOutages: AnyPublisher<[LeoHostID: LeoOfflineHost], Never> {
        machines.connectionStates.map { [weak machines] states in
            guard let machines else { return [:] }
            return Dictionary(uniqueKeysWithValues: machines.machines.compactMap { host -> (LeoHostID, LeoOfflineHost)? in
                guard host != .local else { return nil }
                let lastSeen = machines.lastConnectedAt(for: host)
                switch states[host] {
                case .connected: return nil
                case .failed: break
                case .connecting, nil: guard lastSeen != nil else { return nil }
                }
                return (host, LeoOfflineHost(machine: host.displayName, lastSeen: lastSeen))
            })
        }.eraseToAnyPublisher()
    }

    /// `hostOutages`, re-emitted every minute so the ages ("4 min ago") move on.
    var hostOutagesRefreshing: AnyPublisher<[LeoHostID: LeoOfflineHost], Never> {
        Publishers.CombineLatest(hostOutages, Timer.publish(every: 60, on: .main, in: .common).autoconnect().prepend(Date()))
            .map(\.0).eraseToAnyPublisher()
    }

    /// Keeps every queued review alive until its machine connects, with no window needed. Made on
    /// first use, after a test has pointed `reviewDrafts` somewhere.
    private(set) lazy var queuedReviews = LeoQueuedReviewKeeper(drafts: reviewDrafts, sessions: reviewSessions) { [weak self] hostKey, agent in
        guard let self, let host = LeoAgentMachineID.host(for: hostKey), host == .local || machines.configuration(for: host) != nil else { return nil }
        return makeReviewSession(for: host, agent: agent)
    }
    /// Per machine, bumped on EVERY `connectionTarget` transition
    /// (connecting/connected/failed) -- never just when its generation
    /// changes. A machine's generation alone is not enough to guard
    /// `applyConnected`'s async resource build: a `.failed` published for
    /// the SAME generation as a `.connecting` that's still mid-flavor-
    /// detection would otherwise leave the stale `.connected` build free to
    /// install over it once its `await` finally resolves. Never reset, not
    /// even when the machine leaves: a machine added back must not restart
    /// the count and let an older build of the same name through.
    var connectionSequences: [LeoHostID: Int] = [:]
    /// Each machine's feed, read for a daemon that dropped behind a
    /// connection the registry still holds up.
    var daemonLoss = LeoDaemonLossDetector()
    private(set) var isShutDown = false
    /// Runs the one liveness check per wake (D-061); removed with `self`.
    private var wakeObservation: LeoNotificationObservation?
    private var presenceActivationObservation: LeoNotificationObservation?
    /// Polls every connected machine's load for the sidebar headers (S9).
    let statsPoller: LeoMachineStatsPoller
    /// App activation and defaults changes, each re-evaluating `statsPoller`.
    private var statsObservations: [LeoNotificationObservation] = []
    /// B5: the managed daemon's launch step, set by the app before `start()`.
    var managedStartup: (@MainActor () async -> Void)?
    #if DEBUG
    private let openFileFixture = LeoOpenFileFixture()
    private let agentEditFixture = LeoAgentEditFixture()
    private let navigationFixture = LeoNavigationFixture()
    private let editorFixture = LeoEditorFixture()
    private let changesFixture = LeoChangesFixture()
    private var machinesFixture: AnyObject?
    private var agentPaneFixture: AnyObject?
    #endif

    /// Pure composition helper: builds a socket daemon client bound to one
    /// socket path. Kept free of runtime/async state so it can be constructed
    /// and tested without spinning up detection.
    nonisolated static func makeClient(
        socketPath: String = LeoLocalDaemon.socketPath,
        transport: any LeoDaemonTransport = LeoUnixSocketTransport()
    ) -> LeoSocketDaemonClient {
        LeoSocketDaemonClient(socketPath: socketPath, transport: transport)
    }

    convenience init(
        defaults: UserDefaults = .ghostty, pluginLinks: (@MainActor (LeoRuntime) -> LeoPluginInstallLinkRouter)? = nil
    ) {
        let socketPath = LeoLocalDaemon.socketPath
        var activity = LeoRuntime.makeSocketOrLegacyActivitySource(socketPath: socketPath)
        var transport: any LeoDaemonTransport = LeoUnixSocketTransport()
        #if DEBUG
        if let fixture = LeoAttentionFixture.loadFile() {
            activity = LeoAttentionFixture.wrap(activity, overlay: fixture.attention, dispatches: fixture.dispatches, usage: fixture.usage, turns: fixture.turns, actions: fixture.actions, compactions: fixture.compactions, control: fixture.control, dispatchMoves: fixture.dispatchMoves, environments: fixture.environments, appearance: fixture.appearance)
            if let mode = fixture.control { transport = LeoControlFixtureTransport(base: transport, mode: mode) }
            if let environments = fixture.environments { transport = LeoEnvironmentsFixtureTransport(base: transport, fixture: environments) }
        }
        // LEO_PROGRESS_FIXTURE: scripted agent tasks (see LeoProgressFixture).
        if let progress = LeoProgressFixture.loadFile() { activity = LeoProgressFixture.wrap(activity, file: progress) }
        #endif
        let daemon = LeoRuntime.makeClient(socketPath: socketPath, transport: transport)
        self.init(
            daemon: daemon, cli: LeoCLI(runner: LeoProcessRunner()), activitySource: activity, defaults: defaults,
            templateFetchRunner: LeoProcessRunner(), machineRunner: LeoProcessRunner(),
            recoveryPathMonitor: LeoNWPathMonitoring(), pluginLinks: pluginLinks
        )
    }

    convenience init(
        daemon: any LeoDaemonClient, cli: LeoCLI, activity: LeoActivityClient, defaults: UserDefaults = .standard,
        templateFetchRunner: any LeoProcessRunning, machineRunner: any LeoProcessRunning
    ) {
        self.init(
            daemon: daemon, cli: cli, activitySource: LeoSidebarActivitySource(client: activity), defaults: defaults,
            templateFetchRunner: templateFetchRunner, machineRunner: machineRunner
        )
    }

    /// `templateFetchRunner` runs a remote host's one-off
    /// `ssh … leo template list --json` (B-061); `machineRunner` runs the
    /// ssh home resolution, dispatch-access probe and pane focus (B-194).
    /// Deliberately no defaults: every caller but the app's own
    /// `init(defaults:)` is a test, and a test that forgot either would ssh
    /// into a real host.
    init(
        daemon: any LeoDaemonClient, cli: LeoCLI, activitySource: LeoSidebarActivitySource, defaults: UserDefaults = .standard,
        templateFetchRunner: any LeoProcessRunning,
        hostConnectionTransport: any LeoDaemonTransport = LeoUnixSocketTransport(),
        machineRunner: any LeoProcessRunning,
        machineSSHExecutable: URL = URL(fileURLWithPath: "/usr/bin/ssh"),
        machineLegacySocketDirectory: URL = LeoTunnelOrphanStore.defaultLegacySocketDirectory,
        machineControlSocketDirectory: URL? = LeoControlSocketDirectory.default,
        makeTunnel: @escaping LeoTunnelFactory = LeoMachineConnectionEnvironment.realTunnel,
        remoteDaemon: LeoRemoteDaemonFactory? = nil,
        machineRetrySleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        streamRedialSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        feedsRemoteMachines: Bool = LeoRuntime.feedsRemoteMachinesByDefault,
        notificationCenter: any LeoNotificationPosting = LeoUserNotificationCenter(),
        presenceSystem: any LeoPresenceSystem = LeoSystemPresenceSources(),
        notificationSettings: any LeoNotificationSettingsSource = LeoUserNotificationSettings(),
        sleepGate: any LeoSleepGating = LeoSystemSleepGate(),
        focusedAgentSink: (@Sendable (LeoAgentRow.ID?) async -> Void)? = nil,
        wakeNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter,
        appActivationNotifications: NotificationCenter = .default,
        recoveryPathMonitor: (any LeoNetworkPathMonitoring)? = nil,
        terminalFileDropDependencies: LeoTerminalFileDropDependencies? = nil,
        chatClient: (any LeoChatClient)? = nil,
        pluginLinks makePluginLinks: (@MainActor (LeoRuntime) -> LeoPluginInstallLinkRouter)? = nil
    ) {
        // First, before anything that connects a machine reads its defaults.
        LeoMachineDefaultsMigration(defaults: defaults).run()
        self.cli = cli
        self.defaults = defaults
        localDaemon = daemon
        localActivitySource = activitySource
        let pairing = LeoRuntime.makePairing(
            cli: cli, defaults: defaults, processRunner: machineRunner, sshExecutable: machineSSHExecutable.path,
            localTransport: hostConnectionTransport, sockets: pairingSockets
        )
        self.pairing = pairing
        self.remoteDaemon = remoteDaemon ?? LeoRuntime.tunnelledDaemon(probe: hostConnectionTransport, pairing: pairing)
        self.streamRedialSleep = streamRedialSleep
        self.feedsRemoteMachines = feedsRemoteMachines
        self.terminalFileDropDependencies = terminalFileDropDependencies
        let orphanStore = LeoTunnelOrphanStore(defaults: defaults, legacySocketDirectory: machineLegacySocketDirectory)
        self.orphanStore = orphanStore
        let model = LeoSidebarModel(
            preferencesStore: LeoUserDefaultsSidebarPreferencesStore(defaults: defaults)
        )
        let registry = LeoWindowSessionRegistry()
        self.model = model
        pluginSurfaces = LeoPluginSurfaces(agents: { [weak model] in
            // Top-level agents only (dispatches have no plugin slots); a moved agent's dormant row isn't one.
            model?.rows.filter { $0.movedTo == nil }.map { LeoPluginAgentRef(machine: $0.host.displayName, name: $0.name) } ?? []
        })
        builtInPanes = LeoBuiltInPaneSettings(defaults: defaults)
        liveTerminalInChat = LeoLiveTerminalInChatSetting(defaults: defaults)
        paneDock = LeoPaneDockStore(defaults: defaults)
        ideLayout = LeoIDELayoutStore(defaults: defaults)
        self.registry = registry
        drawerSwitchSubscription = LeoDrawerTerminalSwitch.closeShellsWhenTurnedOff(settings: builtInPanes) { [weak registry] in
            registry?.sessions.forEach { $0.drawerEnvironment?.pool.closeAll() }
        }
        weak var weakSelf: LeoRuntime?
        attentionNotifications = LeoAttentionController(
            center: notificationCenter, defaults: defaults, isLive: { weakSelf?.isFeedLive($0) ?? false }
        )
        let toasts = LeoToastCenter(
            uptime: { ProcessInfo.processInfo.systemUptime },
            sleep: { try await Task.sleep(for: .seconds($0)) },
            announce: LeoToastCenter.accessibilityAnnouncer(),
            open: { weakSelf?.openToastTarget($0) },
            openInbox: { weakSelf?.openInboxFromToast() }
        )
        self.toasts = toasts
        let alerts = LeoAlertCoordinator(
            context: LeoRuntime.alertContext { weakSelf }, toasts: toasts, attentionBanners: attentionNotifications,
            center: notificationCenter)
        self.alerts = alerts
        progressNotifier = LeoProgressNotifier(
            center: notificationCenter,
            isEnabled: { weakSelf?.attentionNotifications.isEnabled ?? false },
            isWatching: { id in
                // The chat host's own rule: a terminal tab covering the agent
                // in the key window means it isn't on screen.
                let session = (NSApp.keyWindow?.windowController as? TerminalController)?.leoSession
                return LeoProgressWatching.isWatching(
                    id, isAppActive: NSApp.isActive && session != nil, showsTerminalTab: session?.terminals.selection != nil,
                    selected: weakSelf?.model.actionableSelection?.id
                )
            },
            isLive: { weakSelf?.feeds.contains($0) ?? false },
            displayName: { id in weakSelf?.model.rows.first { $0.id == id }?.displayName }
        )
        let requestConfigStore = LeoRequestConfigStore()
        self.requestConfigStore = requestConfigStore
        let host = GhosttyAttachContentHost(registry: registry, requestConfigStore: requestConfigStore)
        attachHost = host
        let machines = LeoMachineRegistry(
            store: LeoHostStore(defaults: defaults),
            environment: LeoMachineConnectionEnvironment(
                orphanStore: orphanStore,
                runner: machineRunner,
                sshExecutable: machineSSHExecutable,
                transport: hostConnectionTransport,
                legacySocketDirectory: machineLegacySocketDirectory,
                controlSocketDirectory: machineControlSocketDirectory,
                makeTunnel: makeTunnel
            ),
            sleep: machineRetrySleep,
            recoveryTriggers: LeoSystemRecoveryTriggers(
                wakeCenter: wakeNotifications, activationCenter: appActivationNotifications, pathMonitor: recoveryPathMonitor
            ),
            connectionTarget: { host, generation, state in
                weakSelf?.applyConnection(host: host, generation: generation, state: state)
            }
        )
        self.machines = machines
        agentBrowsers = Self.makeAgentBrowsers(
            machines: machines, defaults: defaults, poster: notificationCenter,
            notificationsEnabled: { weakSelf?.attentionNotifications.isEnabled ?? false },
            displayName: { id in weakSelf?.model.rows.first { $0.id == id }?.displayName },
            workspace: { key in weakSelf?.model.snapshot(for: key.host)?.rows.first { $0.name == key.agent }?.workspace }
        )
        let resolveExecutable = {
            let override = defaults.string(forKey: "leo.executablePath")
            return try LeoCLI(executableOverride: override, runner: cli.runner).resolveExecutable()
        }
        let dispatchAccessProbe = LeoDispatchAccessProbe(
            runner: machineRunner,
            executable: resolveExecutable,
            sshExecutable: machineSSHExecutable.path,
            hosts: { [weak machines] in machines?.configurations ?? [] }
        )
        attachCoordinator = LeoAttachCoordinator(
            host: host,
            executable: resolveExecutable,
            remoteCommandBuilder: { [weak machines, weak model] identity, access in
                guard let configuration = machines?.configuration(for: identity.host) else {
                    throw LeoDaemonError.hostUnavailable("Remote host \(identity.host.displayName) is not configured")
                }
                let command = LeoSSHCommand(configuration: configuration)
                if let dispatchID = identity.dispatchID { return try command.attachShellCommand(dispatchID: dispatchID, access: access) }
                return try command.attachShellCommand(agent: identity.name, features: model?.features(for: identity.host) ?? .none)
            },
            dispatchAccess: { host in await dispatchAccessProbe.access(for: host) },
            daemonFeatures: { [weak model] host in model?.features(for: host) ?? .none },
            report: { [weak model] error in
                // A dispatch has no row of its own to carry the error.
                if error.identity.dispatchID != nil {
                    model?.setPanelError(error.message)
                    return
                }
                let id = LeoAgentRow.ID(host: error.identity.host, name: error.identity.name)
                model?.setRowError(error.message, for: id)
            },
            lifecycleEventHandled: { _ in weakSelf?.terminalFileDropContextDidChange() },
            attachmentChanged: { weakSelf?.terminalFileDropContextDidChange() },
            focusedIdentityChanged: { identity in weakSelf?.focusedAgentChanged(identity) },
            linkStateChanged: { [weak model] links in model?.receiveAttachLinks(links) }
        )
        let pickerRouter = LeoWindowPickerRouter()
        let router = LeoNewSurfaceRouter(
            attach: { [weak attachCoordinator] identity, request, placement in
                guard let attachCoordinator else {
                    return .failure(.init(identity: identity, kind: .openFailed("Leo runtime is unavailable")))
                }
                return await attachCoordinator.attach(identity: identity, request: request, placement: placement).map { _ in () }
            },
            openPlainShell: { [weak attachCoordinator] request in
                guard let attachCoordinator else {
                    return .failure(.init(
                        identity: LeoAgentIdentity(host: .local, name: ""),
                        kind: .openFailed("Leo runtime is unavailable")
                    ))
                }
                return await attachCoordinator.openPlainShell(request: request).map { _ in () }
            },
            presentSpawn: { [weak pickerRouter] request, complete in
                guard let pickerRouter else {
                    complete(nil)
                    return
                }
                pickerRouter.presentSpawn(for: request, completion: complete)
            },
            isRequestValid: { [weak registry] request in
                guard let controller = registry?.controller(for: request.origin) else { return false }
                if case .placeholder(let surfaceID) = request.disposition {
                    return if let surfaceID {
                        controller.leoSession?.placeholderSurfaceIDs.contains(surfaceID) == true
                    } else {
                        controller.surfaceTree.isEmpty
                    }
                }
                return true
            },
            onFailure: { [weak model, weak pickerRouter] request, error in
                model?.setPanelError(error.message)
                pickerRouter?.reportFailure(error, for: request)
            },
            onRequestEnded: { [weak requestConfigStore, weak pickerRouter] request in
                requestConfigStore?.drop(for: request.id)
                pickerRouter?.requestEnded(request)
            }
        )
        self.newSurfaceRouter = router
        self.picker = pickerRouter
        // A window's requests must not outlive its session: once the
        // session unregisters (window closed), any request still pending
        // for it can never be validly resolved (no controller to attach
        // into). This is the fallback path -- `report()` only runs the next
        // time *some* session's state changes or a new one is made, which
        // may be a while (or never, for a single-window quit). The prompt
        // path is `LeoWindowSession.onWindowWillClose`, wired in
        // `makeWindowSession(for:)` to call this same teardown immediately.
        // Both call `router.invalidate`/`pickerRouter.unregister`/
        // `attachCoordinator.windowClosed`, which are idempotent, so running
        // it twice for the same window is harmless.
        registry.onUnregistered = { [weak router, weak pickerRouter, weak attachCoordinator, weak requestConfigStore] windowID in
            requestConfigStore?.releaseStartScreen(windowID)
            router?.invalidate(origin: windowID)
            pickerRouter?.unregister(origin: windowID)
            attachCoordinator?.windowClosed(windowID)
        }

        // `actions` doesn't exist yet at the point `feeds` is constructed
        // (its `refresh` closure below needs `feeds`), so the feeds'
        // manual-refresh callback is wired through this box instead of
        // capturing `actions` directly -- filled in immediately after
        // `actions` is created.
        // Captured strongly by the feeds' closure below (kept alive exactly
        // as long as `feeds` is), while the box itself only holds `actions`
        // weakly -- so this cannot create a `feeds` <-> `actions` retain
        // cycle even though `actions`' own `refresh` closure also captures
        // `feeds` (weakly, see below).
        let actionsBox = LeoAgentActionsBox()
        let localChatClient = chatClient ?? LeoChatPaneModel.makeClient(
            socketPath: LeoLocalDaemon.socketPath, transport: LeoUnixSocketTransport(), bearer: pairing.bearer(for: .local)
        )
        self.localChatClient = localChatClient
        // Nothing is bound until a machine connects (`LeoRuntime+Machines`).
        let unread = LeoChatUnreadStore()
        #if DEBUG
        unread.fixtureCounts = LeoAttentionFixture.loadFile()?.unread
        #endif
        self.unread = unread
        let inbox = LeoInboxModel(persistence: .userDefaults(defaults), pairing: pairing)
        self.inbox = inbox
        #if DEBUG
        LeoInboxFixture.loadFile()?.install(into: inbox)
        #endif
        let chat = LeoChatPaneModel(
            clients: [:], recorder: LeoChatVoiceRecorder(),
            attachmentDirectory: LeoChatPaneModel.defaultAttachmentDirectory,
            onRead: { [weak unread, weak inbox, alerts] in
                unread?.clear($0)
                inbox?.agentOpened($0)
                alerts.chatOpened($0)
            },
            pairing: pairing
        )
        self.chat = chat
        let chatRelay = LeoOrderedRelay<LeoChatFeedDelivery> { [weak chat, weak unread, weak inbox, weak registry, alerts] delivery in
            // Count first (a shown, read agent doesn't count), then let a
            // window showing the sending agent's terminal open Chat, then the
            // pane merges the message and marks it read.
            await MainActor.run {
                unread?.receive(delivery, isOnScreen: { chat?.marksRead($0) ?? false })
                inbox?.receive(delivery)
                if unread?.isBound(delivery.host) == true, let agent = LeoChatAutoOpen.agent(sending: delivery) {
                    registry?.sessions.forEach { $0.openChatIfSent(by: agent) }
                }
            }
            await alerts.chat(delivery)
            await chat?.handle(delivery)
        }
        self.chatRelay = chatRelay
        // `@Published` sends before it stores; hop a turn so the session's
        // selection and the store's counts read the new values.
        model.$selection.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak registry, weak unread] _ in
                MainActor.assumeIsolated {
                    guard let unread else { return }
                    registry?.sessions.forEach { $0.selectionChanged(unreadCount: unread.count(for:)) }
                }
            }
            .store(in: &unreadOpenSubscriptions)
        unread.$counts.map(\.unreadAgents).removeDuplicates()
            .sink { [weak model] agents in MainActor.assumeIsolated { model?.unreadAgents = agents } }
            .store(in: &unreadOpenSubscriptions)
        unread.$counts.receive(on: DispatchQueue.main)
            .sink { [weak registry, weak unread] _ in
                MainActor.assumeIsolated {
                    guard let unread else { return }
                    registry?.sessions.forEach { $0.unreadChanged(unreadCount: unread.count(for:)) }
                }
            }
            .store(in: &unreadOpenSubscriptions)
        let feeds = LeoMachineFeeds(dependencies: .init(
            localDaemon: daemon, localActivity: activitySource,
            onManualRefresh: { [actionsBox] in actionsBox.actions?.invalidateTemplateCache() },
            onAttentionTransitions: { transitions in weakSelf?.attentionTransitionsCommitted(transitions) },
            onAttentionBaseline: { host, waiting in weakSelf?.alerts.baselineApplied(host: host, waiting: waiting) },
            onAgentsListed: { host, names in weakSelf?.alerts.agentsListed(host: host, names: names) },
            onTaskFinishes: { host, finishes in
                guard let notifier = weakSelf?.progressNotifier else { return }
                Task { await notifier.handle(host: host, finishes: finishes) }
            },
            onChat: { host, signal in chatRelay.send(LeoChatFeedDelivery(host: host, signal: signal)) },
            onSectionLayout: { [weak model] host, layout in model?.receiveSectionLayout(layout, for: host) },
            onTurnsChanged: { [weak model] host, agent in model?.turnsChanged.send(LeoAgentTurnsChanged(host: host, agent: agent)) },
            onSnapshot: { [weak model] host, snapshot in
                model?.receive(snapshot, for: host)
                // B-270: a hello advertising dispatch placement re-attaches
                // what attached before it.
                weakSelf?.attachCoordinator.daemonFeaturesChanged()
                weakSelf?.snapshotLanded(snapshot)
                weakSelf?.feedSnapshotLanded(snapshot, for: host)
                weakSelf?.agentBrowsers.snapshotLanded(snapshot, for: host)
                weakSelf?.plugins?.agentsDidChange()
                weakSelf?.pluginSurfaces.reconcileAccessories()
                // A hello may have added or dropped `machine_stats`.
                weakSelf?.statsPoller.reconcile()
            }
        ))
        self.feeds = feeds
        // `@Published` sends before it stores; hop a turn to read the new snapshots.
        inboxSubscription = model.$snapshots.receive(on: DispatchQueue.main)
            .sink { [weak inbox, weak model] _ in
                MainActor.assumeIsolated {
                    guard let inbox, let model else { return }
                    inbox.updateAgents(LeoInboxAgents.make(from: model.snapshots))
                }
            }
        focusedAgentRelay = LeoOrderedRelay(sink: focusedAgentSink ?? { [weak feeds] id in await feeds?.setFocusedAgent(id) })
        let clients = LeoRegistryMachineClients(registry: machines)
        self.clients = clients
        let presence = LeoPresenceController(
            system: presenceSystem, isToggleOn: { weakSelf?.attentionNotifications.isEnabled ?? false },
            settings: notificationSettings,
            sleepGate: sleepGate,
            connectedHosts: Self.presenceHosts(machines: machines, clients: clients, isLive: { weakSelf?.isFeedLive($0) ?? false }),
            // The registry publishes before it settles: hop a turn, as the host set does.
            reboundHosts: clients.clientChanges.receive(on: DispatchQueue.main).eraseToAnyPublisher(),
            client: { clients.daemon(for: $0) }, clientID: LeoPresenceClientID.load(from: defaults),
            uptime: { ProcessInfo.processInfo.systemUptime }, sleep: { try await Task.sleep(for: .seconds($0)) })
        self.presence = presence
        // The Notifications pane shows the permission row: re-read it right after the prompt.
        attentionNotifications.onEnabledChange = {
            presence.toggleChanged()
            presence.refreshAuthorization()
        }
        // Settings changes arrive while the app is in the background: look again on return.
        presenceActivationObservation = LeoNotificationObservation(
            center: appActivationNotifications, name: NSApplication.didBecomeActiveNotification
        ) {
            Task { @MainActor in
                presence.refreshAuthorization()
                presence.reprobe()
            }
        }
        toastOverlay = LeoToastOverlayHost(
            center: toasts, isLeoWindow: { ($0.windowController as? TerminalController)?.leoSession != nil },
            fallbackWindow: { TerminalController.preferredParent?.window })
        let statsPoller = Self.makeStatsPoller(clients: clients, model: model, defaults: defaults)
        self.statsPoller = statsPoller
        var actionClients: any LeoMachineClientResolving = clients
        var refreshActions: @MainActor () -> Void = { [weak feeds] in feeds?.refresh() }
        #if DEBUG
        let moveFixture = LeoMoveFixture.isEnabled() ? LeoMoveFixture(model: model) : nil
        if let fixture = moveFixture {
            actionClients = fixture.clients
            refreshActions = { fixture.refresh() }
        }
        #endif
        actions = LeoAgentActions(clients: actionClients, cli: cli, model: model, processRunner: templateFetchRunner) {
            Task { @MainActor in refreshActions() }
        }
        actionsBox.actions = actions
        // A mid-turn move refusal asks the user in whichever window is key.
        moveForceOffers = actions.$forceOffer.compactMap { $0 }.sink { [weak actions] offer in
            guard let actions else { return }
            LeoMoveFlow.offerForce(offer, actions: actions, in: NSApp.keyWindow)
        }
        // A refused move or copy says why, whichever window is key (B-395).
        moveNotices = actions.$moveNotice.compactMap { $0 }.sink { [weak actions] notice in
            guard let actions else { return }
            LeoMoveFlow.show(notice, actions: actions, in: NSApp.keyWindow)
        }
        LeoAgentsMenuController.shared.installMoveShortcuts()
        control = LeoAgentControlModel(clients: clients, confirmClear: { row, window in
            await LeoClearConfirmation.confirm(agent: row.displayName, in: window)
        })
        model.startRequested = { [weak actions] row, completion in actions?.start(row, completion: completion) }
        // Agents ▸ Reconnect (Q7): every machine that isn't connected,
        // including one still connecting.
        model.retryRequested = { [weak machines] in machines?.reconnectUnavailable() }
        model.reconnectRequested = { [weak machines] host in machines?.reconnect(host) }
        model.sectionClients = { [weak clients] host in clients?.daemon(for: host) as? any LeoSectionLayoutClient }
        model.editMachineRequested = { [weak self] host in self?.presentMachinesSettings(selecting: host) }
        model.disableMachineRequested = { [weak machines, weak model] host in
            do { try machines?.setEnabled(host, false) } catch {
                model?.setPanelError("Couldn't disable \(host.displayName): \(error.localizedDescription)")
            }
        }
        model.connectionFailureHint = { [weak machines] host in
            guard let hint = machines?.connectionState(for: host)?.failureHint,
                  let target = machines?.configuration(for: host)?.sshTarget else { return nil }
            return LeoConnectionFailureHint(hint: hint, sshTarget: target)
        }
        registry.pollabilityChanged = { [weak feeds, weak statsPoller] pollable in
            feeds?.setPolling(pollable)
            statsPoller?.setSidebarPollable(pollable)
        }
        model.startDaemonRequested = { [weak self] in
            guard let controller = NSApp.keyWindow?.windowController as? TerminalController else { return }
            self?.startDaemon(in: controller)
        }
        model.sshRequested = { [weak self] target in
            guard let self, let controller = NSApp.keyWindow?.windowController as? TerminalController else { return }
            do {
                guard LeoCommandLauncher.openWindow(in: controller, command: try LeoCommandLauncher.sshHintCommand(target: target)) else {
                    self.model.setPanelError("Unable to open a terminal window")
                    return
                }
            } catch { self.model.setPanelError(error.localizedDescription) }
        }
        model.attachRequested = { [weak attachCoordinator, weak model] row, origin, disposition in
            model?.selectAgentRow(row.id)
            Task { await attachCoordinator?.attach(identity: row.identity, from: origin, disposition: disposition) }
        }
        model.chatRequested = { [weak registry, weak model] row, origin in
            guard let model else { return }
            registry?.showChat(of: row, in: origin, model: model)
        }
        model.dispatchAttachRequested = { [weak attachCoordinator] identity, origin, disposition in
            Task { await attachCoordinator?.attach(identity: identity, from: origin, disposition: disposition) }
        }
        model.focusExistingRequested = { [weak attachCoordinator] row, origin in
            attachCoordinator?.focusExisting(row.identity, from: origin)
        }
        let paneFocuser = LeoDispatchPaneFocuser(runner: machineRunner)
        model.dispatchPaneFocusRequested = { [weak machines, weak model] host, pane, rowID in
            let hosts = machines?.configurations ?? []
            Task { @MainActor in
                do {
                    let command = try LeoDispatchPaneFocus.command(
                        host: host, pane: pane, hosts: hosts, sshExecutable: machineSSHExecutable.path
                    )
                    try await paneFocuser.focus(command)
                } catch {
                    model?.setRowError(LeoDispatchPaneFocusError.message(for: error), for: rowID)
                }
            }
        }
        model.latestFocusReport = { [weak attachCoordinator] in attachCoordinator?.latestFocusReport ?? 0 }

        // `machines`' `connectionTarget` (wired above) closes over
        // `weakSelf`, which can only be set once `self` is fully
        // initialized -- every machine's state transition
        // (connecting/connected/failed), tagged with the generation it
        // belongs to, drives that machine's feed and client.
        weakSelf = self
        pluginLinks = makePluginLinks?(self)
        // Fires at once with today's machines, so the model and feeds know
        // them before any feed delivers (no phantom This Mac section).
        machinesSubscription = machines.$machines.sink { [weak self] in self?.machinesChanged($0) }
        machineStatusesSubscription = machines.machineStatuses.sink { [weak self] in self?.machineStatusesChanged($0) }
        // B-274: a window's editor and browser follow the row it shows.
        attachCoordinator.onRowShown = { [weak registry] windowID, key in
            registry?.rowShown(windowID, key)
        }
        attachCoordinator.onRowMoved = { [weak registry] windowID, key in
            registry?.rowMoved(windowID, key)
        }
        actions.closePanes = { [weak registry] row in
            for session in registry?.sessions ?? [] {
                guard await session.panes.close(.agent(row.identity)) else { return false }
            }
            return true
        }
        // One immediate liveness check per wake, never repeated: a socket
        // that died in sleep shows This Mac as disconnected (D-061). A remote
        // machine is probed by the registry instead (`recover`), where a
        // single slow answer cannot disconnect it.
        wakeObservation = LeoNotificationObservation(center: wakeNotifications, name: NSWorkspace.didWakeNotification) { [weak feeds] in
            Task { @MainActor in feeds?.checkLiveness(on: [.local]) }
        }
        statsObservations = Self.observeStatsInputs(poller: statsPoller, defaults: defaults, activation: appActivationNotifications)
        #if DEBUG
        if LeoMachinesFixture.isEnabled() { machinesFixture = LeoMachinesFixture.arm(model: model) }
        if LeoAgentPaneFixture.isEnabled() { agentPaneFixture = LeoAgentPaneFixture.arm(model: model) }
        if let moveFixture {
            moveFixture.arm()
            moveFixture.seedDestinations(into: actions)
            self.moveFixture = moveFixture
        }
        if let reason = LeoForcedDisconnectFixture.reason() {
            LeoForcedDisconnectFixture.arm(feeds: feeds, reason: reason)
        }
        #endif
    }

    /// What Back and Forward can show, and what they call it, moves with
    /// the machines and their agents.
    func refreshHistories() {
        for session in registry.sessions { session.history.refresh() }
    }

    /// Every snapshot the model receives.
    private func snapshotLanded(_ snapshot: LeoSidebarSnapshot) {
        prunePanes(for: snapshot)
        refreshHistories()
    }

    /// B-274: agents (and dispatches) a connected host no longer lists lose
    /// their panes. Only a list fetched while connected counts -- a failed
    /// fetch or a dropped connection says nothing about who's gone -- and
    /// dispatches only once the host advertises its dispatch tree.
    private func prunePanes(for snapshot: LeoSidebarSnapshot) {
        guard snapshot.connectivity == .connected, snapshot.listRefreshSucceeded, let host = snapshot.advertised.host else { return }
        let names = Set(snapshot.rows.map(\.name))
        let dispatches = Set(snapshot.dispatchChildren.values.flatMap { $0.map(\.id) })
        let knowsDispatches = snapshot.features.contains(.dispatchTree)
        let rows = Dictionary(snapshot.rows.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for session in registry.sessions {
            // A drawer shell goes with its row, even the one on screen: it is not an editor
            // pane's unsaved work, and the row it served is gone or lives on another machine now.
            session.drawerEnvironment?.pool.retain(on: host) { LeoDrawerShellRetention.keep(row: rows[$0]) }
            session.panes.pruneAgents(on: host) { name, dispatchID in
                guard let dispatchID else { return names.contains(name) }
                return !knowsDispatches || dispatches.contains(dispatchID)
            }
            // Dispatch entries stay: a restarted daemon lists its agents before its
            // dispatch baseline. A gone one is skipped for want of a name.
            session.history.prune { item in
                switch item {
                case .agent(let id): id.host == host && !names.contains(id.name)
                case .dispatch, .terminal, .inbox: false
                }
            }
        }
    }

    func start() {
        Self.logger.log("start() called")
        toastOverlay.start()
        let orphanStore = orphanStore
        Task {
            // Must run before any tunnel this launch might start, so a
            // leftover record always describes a process untouched this run.
            await Task.detached {
                orphanStore.reapAtLaunch(inspector: leoTunnelRealInspector, signaller: leoTunnelRealSignaller)
            }.value
            // B5: set up or adopt the local daemon before anything asks it
            // for its flavor or connects to it.
            await managedStartup?()
            let flavor = await LeoSocketDaemonClient.detectFlavor(socketPath: LeoLocalDaemon.socketPath)
            Self.logger.log("detected flavor=\(String(describing: flavor), privacy: .public)")
            feeds.start(pollable: registry.hasPollableSidebar)
            statsPoller.setSidebarPollable(registry.hasPollableSidebar)
            statsPoller.setAppActive(NSApp?.isActive ?? false)
            machines.start(flavor: flavor)
            presence.start()
            queuedReviews.restore()
            startPlugins()
        }
    }

    private func startPlugins() {
        guard !isShutDown, plugins == nil else { return }
        let system = LeoPluginSystem(
            sidebar: model, clients: clients, machineFeeds: .live(sidebar: model, actions: actions), defaults: defaults,
            surfaces: pluginSurfaces, links: pluginLinks)
        plugins = system
        model.pluginSections = system.sections
        pluginSurfaces.attach(system.manager)
        system.start()
        pluginLinks?.markReady()
    }

    /// The app restarted or switched its own daemon: reconnect This Mac.
    /// Every remote machine keeps its tunnel and feed.
    func localDaemonChanged() {
        machines.reconnect(.local)
    }

    /// The quit hook: tears every tunnel down at once under one bound.
    func shutdown() {
        isShutDown = true
        cancelTerminalFileDrops()
        toastOverlay.stop()
        // Withdraw presence before the tunnels go: a remote host is reached through its tunnel.
        let relinquishing = presence.relinquishWork()
        _ = LeoMachineRegistry.blockingWait(for: relinquishing, upTo: .seconds(LeoPresenceController.relinquishBound + 0.5))
        machines.shutdown(alsoAwaiting: [agentBrowsers.shutdown()])
        feeds.stop()
        statsPoller.stop()
        plugins?.shutDown()
    }
    /// How an agent's drawer Terminal starts, from the machine's connection and advertised features now.
    private func drawerShellLaunch(for identity: LeoAgentIdentity) -> LeoDrawerShellLaunch {
        LeoDrawerShellLauncher.choose(
            identity: identity,
            features: model.features(for: identity.host),
            isConnected: model.snapshot(for: identity.host).map { !$0.connectivity.isOffline } ?? false,
            home: NSHomeDirectory(),
            remoteCommand: { [weak machines] identity in
                guard let configuration = machines?.configuration(for: identity.host) else {
                    throw LeoDaemonError.hostUnavailable("Remote host \(identity.host.displayName) is not configured")
                }
                return try LeoSSHCommand(configuration: configuration).shellCommand(agent: identity.name)
            })
    }

    func makeWindowSession(for controller: TerminalController) -> LeoWindowSession {
        let session = registry.makeSession(
            window: controller.window, controller: controller, defaults: defaults,
            makeFileAccess: { [weak machines] host in
                guard let machines else { throw LeoFileAccessError.unavailable(reason: "Leo is shutting down") }
                let access = try machines.makeFileAccess(for: host)
                #if DEBUG
                return LeoSlowSaveFixture.wrapIfSet(access)
                #else
                return access
                #endif
            },
            agentBrowsers: agentBrowsers.browsers
        )
        // Captures `sessionID` (a value), not `session` itself -- `session`
        // owns this closure, so capturing `session` here would be a
        // reference cycle (session -> closure -> session) that keeps the
        // window session, and everything it holds, alive forever.
        let sessionID = session.id
        session.history.title = { [weak model, weak terminals = session.terminals] item in
            model?.historyTitle(of: item, terminals: terminals)
        }
        session.builtInPanes = builtInPanes
        session.paneDock = paneDock
        session.ideLayout = ideLayout
        session.agentActivity = { [weak model] in model?.activityLines(for: $0) ?? Just(nil).eraseToAnyPublisher() }
        session.panes.agentDisplayName = { [weak model] key in model?.rows.first { LeoRowKey.agent($0.identity) == key }?.displayName }
        session.pluginSurfaces = pluginSurfaces
        session.isHostOffline = { [weak machines] host in
            guard case .failed = machines?.connectionState(for: host) else { return false }
            return true
        }
        session.ripgrepAvailability = ripgrepAvailability
        session.gitWorkspace = { [weak machines] host, directory in
            guard let machines, let runner = try? machines.makeCommandRunner(for: host) else { return nil }
            return LeoGitWorkspace(
                runner: runner, directory: directory, versionCache: machines.gitVersionCache(for: host),
                sleep: { try? await Task.sleep(for: $0) })
        }
        session.makeChangesModel = { [weak self] key, pane in self?.makeChangesModel(for: key, pane: pane) }
        session.makeFileWatcher = { [weak self, weak session] key, pane in
            self?.makeFileWatcher(for: key, pane: pane, window: { session?.window })
        }
        session.pendingSaves = pendingSaves
        session.bind(hostOutages: hostOutagesRefreshing)
        session.drawerEnvironment = LeoDrawerEnvironment(
            shells: LeoDrawerShells(app: { [weak controller] in controller?.ghostty.app }),
            launch: { [weak self] identity in
                self?.drawerShellLaunch(for: identity) ?? .unavailable("Leo is shutting down.")
            },
            focusMain: { [weak controller] in
                if let surface = controller?.focusedSurface { Ghostty.moveFocus(to: surface) }
            })
        session.openPicker = { [weak self] surfaceID in
            guard let self else { return }
            self.openPicker(windowID: sessionID, surfaceID: surfaceID)
        }
        session.onWindowWillClose = { [weak self] in self?.teardownWindow(sessionID) }
        session.splitsIntoShell = { [weak attachHost] in attachHost?.splitsIntoShell(in: sessionID) ?? false }
        session.registerSplitShell = { [weak attachHost] in attachHost?.registerSplitShell($0, in: sessionID) }
        session.savedTerminals = { [weak attachHost] in attachHost?.savedTerminals(in: sessionID) }
        session.hasShownTerminal = { [weak attachCoordinator] agent in
            attachCoordinator?.shownHandle(of: LeoAgentIdentity(host: agent.host, name: agent.name), in: sessionID) != nil
        }
        session.shownTerminalText = { [weak attachCoordinator] agent in
            attachCoordinator?.shownTerminalText(of: LeoAgentIdentity(host: agent.host, name: agent.name), in: sessionID)
        }
        session.terminals.changed = { [weak controller] in controller?.leoTerminalsDidChange() }
        session.selectedAgent = { [weak self] in self?.model.actionableSelection?.id }
        session.unreadCount = { [weak unread] in unread?.count(for: $0) ?? 0 }
        session.latestAgentMessageKind = { [weak unread] in unread?.latestAgentKind(for: $0) }
        // A new window comes up on the shared selection without moving it.
        session.selectionChanged(unreadCount: session.unreadCount)
        wireTerminals(session.terminals, window: sessionID)
        #if DEBUG
        if let fixture = LeoInboxFixture.loadFile() {
            fixture.installShownAgent(into: model)
            session.terminals.selectInbox()
        }
        #endif
        if let window = controller.window {
            let presentation = LeoPickerPresentation(
                window: window,
                router: newSurfaceRouter,
                sidebar: model,
                machines: machines,
                actions: actions,
                setPickerPresented: { [weak session] presented in session?.setPickerPresented(presented) }
            )
            picker.register(presentation, for: sessionID)
        }
        #if DEBUG
        changesFixture.windowCameUp { [weak self, weak session] spec in
            Task { @MainActor in
                guard let self, let session else { return }
                await self.changesFixture.install(spec, into: self.model, session: session)
            }
        }
        openFileFixture.windowCameUp { [weak self, weak session, weak controller] path in
            // Once the controller has finished setting the window up.
            Task { @MainActor in
                guard let self, let session, let controller else { return }
                await self.openFixtureFile(path, in: session) { LeoEditorAlerts.presentError($0, on: controller.window) }
            }
        }
        agentEditFixture.windowCameUp { [weak self, weak session, weak controller] spec in
            Task { @MainActor in
                guard let self, let session, let controller else { return }
                await self.startAgentEditFixture(spec, fixture: self.agentEditFixture, in: session, controller: controller)
            }
        }
        navigationFixture.windowCameUp { [weak self, weak session, weak controller] spec in
            Task { @MainActor in
                guard let self, let session, let controller else { return }
                await self.startNavigationFixture(spec, fixture: self.navigationFixture, in: session, controller: controller)
            }
        }
        editorFixture.windowCameUp { [weak self, weak session, weak controller] spec in
            Task { @MainActor in
                guard let self, let session, let controller else { return }
                await self.startEditorFixture(spec, fixture: self.editorFixture, in: session, controller: controller)
            }
        }
        #endif
        return session
    }

    /// B-332: `controller`, a window AppKit restores at launch, gets its
    /// saved Terminals rows back (`LeoTerminalWindowRestoration`). Its
    /// editor and browser follow the row it shows, as after any switch
    /// (B-274). `false` when no row could be restored.
    func restoreTerminalRows(_ state: LeoTerminalsRestorableState, in controller: TerminalController) -> Bool {
        guard let shown = attachHost.restoreTerminalRows(state.rows, selecting: state.selectedRow, in: controller) else { return false }
        // The row a window opens on adds no step to Back.
        if let window = controller.leoSession?.id {
            LeoShowCause.$current.withValue(.automatic) { registry.rowShown(window, .terminal(shown)) }
        }
        return true
    }

    /// B-057: a window's terminal rows show, close and count their hidden
    /// shells through the coordinator and host.
    private func wireTerminals(_ terminals: LeoWindowTerminals, window: LeoWindowID) {
        terminals.showRequested = { [weak attachCoordinator] id in
            Task { await attachCoordinator?.showTerminal(AttachmentHandle(surfaceID: id, windowID: window)) }
        }
        terminals.closeRequested = { [weak attachCoordinator] id in
            attachCoordinator?.closeTerminal(AttachmentHandle(surfaceID: id, windowID: window))
        }
        terminals.hasBusyHiddenShell = { [weak attachHost] in attachHost?.hiddenTerminalsNeedConfirmQuit(in: window) ?? false }
        wireTerminalMenu(terminals, window: window)
    }

    /// B-177: a terminal row's context menu. Split shows the row, then
    /// makes the split ⌘D would make beside its shell, straight into a
    /// shell inheriting its working directory (B-333); Rename… and Close
    /// act on the shell, shown or hidden.
    private func wireTerminalMenu(_ terminals: LeoWindowTerminals, window: LeoWindowID) {
        let handle: (UUID) -> AttachmentHandle = { AttachmentHandle(surfaceID: $0, windowID: window) }
        terminals.renameRequested = { [weak attachHost] in attachHost?.renameTerminal(handle($0), to: $1) }
        terminals.liveTitle = { [weak attachHost] in attachHost?.liveTitle(of: handle($0)) }
        terminals.closeFromMenuRequested = { [weak attachHost] id in
            Task { await attachHost?.closeTerminalFromMenu(handle(id)) }
        }
        terminals.splitRequested = { [weak attachCoordinator] id, direction in
            Task { await attachCoordinator?.splitTerminal(handle(id), direction: direction) }
        }
    }

    /// B-057: ⌘T and File ▸ New Terminal. A new shell row in `origin`,
    /// shown in its content area (filling a start screen) and selected.
    /// `inheritedConfig` is the triggering terminal's, as for any new
    /// surface (see `routeNewSurface`).
    func newTerminal(origin: LeoWindowID, inheritedConfig: Ghostty.SurfaceConfiguration? = nil) {
        let request = LeoSurfaceRequest(origin: origin, disposition: .content)
        requestConfigStore.set(inheritedConfig, for: request.id)
        Self.logger.log("newTerminal origin=\(origin.rawValue.uuidString, privacy: .public)")
        Task { [weak self] in
            guard let self else { return }
            let result = await attachCoordinator.openPlainShell(request: request)
            requestConfigStore.drop(for: request.id)
            if case .failure(let error) = result, !error.isCancellation { model.setPanelError(error.message) }
        }
    }

    func makeWindowSession() -> LeoWindowSession {
        registry.makeSession(defaults: defaults)
    }

    /// The agent palette's window for the window session `windowID`: built
    /// with the session, hidden until ⌘O (B-142).
    func paletteWindow(for windowID: LeoWindowID) -> NSWindow? {
        picker.paletteWindow(for: windowID)
    }

    /// Tears down everything scoped to `windowID`: any pending new-surface
    /// request, that window's palette presentation (panel, model,
    /// subscriptions) and its attach bookkeeping. Idempotent -- safe to call from both
    /// `LeoWindowSession.onWindowWillClose` (prompt path) and
    /// `registry.onUnregistered` (fallback reconciliation), which may both
    /// fire for the same window.
    private func teardownWindow(_ windowID: LeoWindowID) {
        requestConfigStore.releaseStartScreen(windowID)
        newSurfaceRouter.invalidate(origin: windowID)
        picker.unregister(origin: windowID)
        attachCoordinator.windowClosed(windowID)
    }

    /// B-145: `window` opened as a bare start screen, with no palette to
    /// carry `config` (whatever ⌘N inherited) to the first surface that
    /// fills it -- see `LeoRequestConfigStore.hold(_:forStartScreen:)`.
    func holdStartScreenConfig(_ config: Ghostty.SurfaceConfiguration?, for window: LeoWindowID) {
        requestConfigStore.hold(config, forStartScreen: window)
    }

    /// Begins a new-surface gesture (Cmd+T, Cmd+D, Cmd+N, launch, or the
    /// placeholder's "pick an agent" button) for `origin` and immediately
    /// hands it to the picker. `sourceSurface` is required for `.split` and
    /// ignored otherwise (see `LeoSurfaceRequest`). `inheritedConfig` is the
    /// `Ghostty.SurfaceConfiguration` the triggering gesture carried (e.g.
    /// the focused surface's working directory) -- stashed in
    /// `requestConfigStore` keyed by the request's id, since
    /// `LeoSurfaceRequest` itself stays a pure value type with no AppKit
    /// dependency. `GhosttyAttachContentHost` consumes it when it actually
    /// creates the destination surface.
    func routeNewSurface(
        _ disposition: LeoSurfaceDisposition,
        origin: LeoWindowID,
        sourceSurface: UUID? = nil,
        inheritedConfig: Ghostty.SurfaceConfiguration? = nil
    ) {
        route(LeoSurfaceRequest(origin: origin, disposition: disposition, splitSourceSurface: sourceSurface), inheritedConfig: inheritedConfig)
    }

    /// `routeNewSurface` for a request already made.
    private func route(_ request: LeoSurfaceRequest, inheritedConfig: Ghostty.SurfaceConfiguration?) {
        Self.logger.log("routeNewSurface disposition=\(String(describing: request.disposition), privacy: .public) origin=\(request.origin.rawValue.uuidString, privacy: .public)")
        requestConfigStore.set(inheritedConfig, for: request.id)
        newSurfaceRouter.begin(request)
        picker.present(request: request)
    }

    func openPicker(windowID: LeoWindowID, surfaceID: UUID?) {
        routeNewSurface(.placeholder(surfaceID: surfaceID), origin: windowID)
    }

    func resolveExecutablePath() throws -> String {
        let override = defaults.string(forKey: "leo.executablePath")
        return try LeoCLI(executableOverride: override, runner: cli.runner).resolveExecutable()
    }

    private func startDaemon(in controller: TerminalController) {
        do {
            let command = try LeoCommandLauncher.startDaemonCommand(executablePath: resolveExecutablePath())
            guard LeoCommandLauncher.openWindow(in: controller, command: command) else {
                model.setPanelError("Unable to open a terminal window")
                return
            }
        } catch {
            model.setPanelError(error.localizedDescription)
        }
    }

    nonisolated static func makeSocketOrLegacyActivitySource(
        socketPath: String,
        observeConfig: @escaping @Sendable () -> LeoObserveConfig? = LeoLocalDaemon.observeConfig
    ) -> LeoSidebarActivitySource {
        LeoSidebarActivitySource(
            events: {
                AsyncStream { continuation in
                    let task = Task {
                        if await LeoSocketDaemonClient.detectFlavor(socketPath: socketPath) == .socketEvents {
                            let client = LeoSocketActivityClient(socketPath: socketPath)
                            for await event in await client.events() { continuation.yield(event) }
                            continuation.finish()
                            return
                        }
                        let config = await Task.detached { observeConfig() }.value
                        guard let config else { continuation.finish(); return }
                        let client = LeoActivityClient(config: config)
                        for await event in await client.events() {
                            guard !Task.isCancelled else { break }
                            continuation.yield(event)
                        }
                        continuation.finish()
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
            },
            observedState: {
                if await LeoSocketDaemonClient.detectFlavor(socketPath: socketPath) == .socketEvents {
                    return try await LeoSocketActivityClient(socketPath: socketPath).fetchState()
                }
                let config = await Task.detached { observeConfig() }.value
                guard let config else { return LeoObservedState(agents: []) }
                return try await LeoActivityClient(config: config).fetchState()
            }
        )
    }
}

/// Breaks the `feeds` <-> `actions` construction cycle in `LeoRuntime.init`:
/// the feeds' list-refresh callback needs to reach `actions`, but `actions`
/// isn't constructed until after `feeds` (its own `refresh` closure needs
/// `feeds`). Held weakly by the callback and filled in once, immediately
/// after `actions` exists.
@MainActor private final class LeoAgentActionsBox: @unchecked Sendable {
    weak var actions: LeoAgentActions?
}
