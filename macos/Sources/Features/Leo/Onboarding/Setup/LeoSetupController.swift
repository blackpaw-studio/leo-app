import AppKit
import Combine
import LeoKit

/// Decides when first-run setup appears and runs it: the trigger on a live
/// local daemon, Help ▸ Set Up Leo…, and the plumbing between the flow model
/// and the daemon (config client, spawn, remembered state). Alert-free: the
/// window's own sheets do the asking.
@MainActor final class LeoSetupController {
    struct Services {
        /// This Mac's daemon client, nil while it has none.
        var localDaemon: @MainActor () -> (any LeoDaemonClient)?
        var detector: LeoHarnessDetector
        var makeSurface: @MainActor (LeoSetupSignInRequest) -> Ghostty.SurfaceView?
        /// Selects the new agent in the sidebar and opens it.
        var openAgent: @MainActor (LeoAgent) -> Void
        var leoHome: String
    }

    private let services: Services
    private let store: LeoSetupStore
    private let tips: LeoTipCenter
    private let environment: [String: String]
    private let isDebugBuild: Bool
    private var window: LeoSetupWindowController?
    private var subscription: AnyCancellable?
    private var wasLive = false
    /// One answer per live episode, shared by the trigger and the Claude offer.
    private let decisions = LeoSetupDecisionCache()
    /// Told what kind of install this is once the daemon's config has been read: What's New waits for it.
    var onInstallKind: (@MainActor (LeoInstallKind) -> Void)?

    init(
        services: Services, store: LeoSetupStore, tips: LeoTipCenter,
        environment: [String: String] = ProcessInfo.processInfo.environment, isDebugBuild: Bool = LeoSetupLaunchPolicy.isDebugBuild
    ) {
        self.services = services
        self.store = store
        self.tips = tips
        self.environment = environment
        self.isDebugBuild = isDebugBuild
        tips.isSetupOpen = { [weak self] in self?.window?.isVisible ?? false }
    }

    /// Watches This Mac's snapshots for a live local daemon.
    func start(model sidebar: LeoSidebarModel) {
        subscription = sidebar.$snapshots.map { $0[.local] }.sink { [weak self] snapshot in
            let isLive = snapshot?.connectivity == .connected && snapshot?.advertised.host == .local
            Task { @MainActor in self?.daemonLiveness(isLive) }
        }
    }

    /// Help ▸ Set Up Leo…: always available, and add-only.
    func presentManually() {
        if let window { window.show(); return }
        present()
    }

    /// Whether setup owns this first run: it will show, or was finished or skipped.
    /// The Claude offer defers to it; step 2 covers Claude. While the config
    /// can't be read it keeps deferring: the offer is never spent on a guess.
    func ownsFirstRun() async -> Bool {
        if store.state != .pending { return true }
        return await shouldShowAutomatically() ?? true
    }

    /// Help ▸ Reset Tips.
    func resetTips() { tips.resetAll() }

    // MARK: trigger

    private func daemonLiveness(_ isLive: Bool) {
        let becameLive = isLive && !wasLive
        wasLive = isLive
        guard isLive else { decisions.reset(); return }
        // A failed config read is retried on the following snapshots.
        guard becameLive || decisions.needsRetry else { return }
        Task { @MainActor in
            if await shouldShowAutomatically() == true { present() }
        }
    }

    /// nil when the daemon's config couldn't be read; not remembered.
    private func shouldShowAutomatically() async -> Bool? {
        await decisions.decide { [self] in await evaluateTrigger() }
    }

    private func evaluateTrigger() async -> Bool? {
        guard let daemon = services.localDaemon(), let config = daemon.configClient(),
              let templates = try? await config.collection("templates"), let agents = try? await daemon.listAgents()
        else { return nil }
        let templateNames = Set(templates.items.map(\.name))
        let shouldShow = LeoOnboardingTrigger.shouldShow(
            daemonLive: true, agentCount: agents.count, templateNames: templateNames, state: store.state,
            isDevLaunch: LeoSetupLaunchPolicy.isDevLaunch(environment: environment, isDebugBuild: isDebugBuild),
            forced: LeoSetupLaunchPolicy.isForced(environment: environment))
        onInstallKind?(LeoInstallKind.derive(
            stateAtLaunch: store.state, setupWillShow: shouldShow, agentCount: agents.count,
            customTemplateCount: templateNames.subtracting(["assistant"]).count))
        return shouldShow
    }

    // MARK: window

    private func present() {
        guard window == nil else { return }
        let store = store, services = services
        let flow = LeoSetupFlowModel(
            dependencies: LeoSetupDependencies(
                detect: { await services.detector.detectAll() },
                loadExisting: { try await Self.loadExisting(services: services, store: store) },
                execute: { writes, previous, progress in await Self.execute(writes, previous, progress, services: services, store: store) },
                leoHome: services.leoHome),
            onFinish: { [weak self] agent in self?.finished(agent) },
            onSkip: { [weak self] in self?.skipped() })
        let controller = LeoSetupWindowController(
            model: flow, signInRequest: { await Self.signInRequest($0, detector: services.detector) },
            makeSurface: { services.makeSurface($0) }, onClosed: { [weak self] in self?.windowClosed() })
        window = controller
        controller.show()
        Task { await flow.loadExisting() }
    }

    private func finished(_ agent: LeoAgent?) {
        store.setState(.completed)
        window?.close()
        if let agent { services.openAgent(agent) }
    }

    private func skipped() {
        if store.state == .pending { store.setState(.skipped) }
    }

    private func windowClosed() {
        window = nil
        tips.refresh()
    }

    // MARK: daemon plumbing

    private static func loadExisting(services: Services, store: LeoSetupStore) async throws -> LeoSetupExisting {
        guard let daemon = await services.localDaemon(), let config = daemon.configClient() else { throw LeoDaemonError.transport("No local daemon") }
        async let templates = config.collection("templates")
        async let agents = daemon.listAgents()
        // A machine with no delegation block answers an error: that is "not configured".
        let delegation = try? await config.delegation()
        return LeoSetupExisting(
            templates: try await templates.items, agentNames: Set(try await agents.map(\.name)), delegation: delegation,
            pendingValues: store.pendingValues)
    }

    private static func execute(
        _ writes: [LeoSetupWrite], _ previous: LeoSetupOutcome?, _ progress: @escaping @Sendable (Int, LeoSetupItemState) -> Void,
        services: Services, store: LeoSetupStore
    ) async -> LeoSetupOutcome {
        guard let daemon = await services.localDaemon(), let config = daemon.configClient() else {
            let ordered = LeoSetupExecutor.ordered(writes)
            let states = ordered.indices.map { index -> LeoSetupItemState in
                index == 0 ? .failed("Not connected to this Mac's leo daemon.") : .pending
            }
            return LeoSetupOutcome(writes: ordered, states: states, agent: nil)
        }
        let executor = LeoSetupExecutor(client: config) { request in try await daemon.spawn(request) }
        let outcome = await executor.run(writes, resuming: previous, progress: progress)
        store.setPendingValues(outcome.pendingValues(from: store.pendingValues))
        return outcome
    }

    private static func signInRequest(_ harness: LeoHarness, detector: LeoHarnessDetector) async -> LeoSetupSignInRequest? {
        guard let arguments = harness.loginArguments, let launch = await detector.launch(for: harness),
              let executable = try? leoShellQuote(launch.path)
        else { return nil }
        return LeoSetupSignInRequest(
            harness: harness, command: ([executable] + arguments).joined(separator: " "), environment: launch.environment)
    }
}
