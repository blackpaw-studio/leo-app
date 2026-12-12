import Combine
import Foundation
import LeoKit

extension LeoRuntime {
    /// The Changes review for an agent row; nil for a terminal, the start screen and a dispatch
    /// (a dispatch can't receive a review message). The git workspace is built when the model first
    /// asks, with its own file access for untracked files, and rebuilt if its connection drops.
    func makeChangesModel(for key: LeoRowKey, pane: LeoRowPane) -> LeoChangesModel? {
        guard case .agent(let host, let name, let dispatchID) = key, dispatchID == nil else { return nil }
        // Files' root when it is open (it can be browsing elsewhere), else the agent's own folder, so the
        // review doesn't wait for Files.
        let rowWorkspace: @MainActor () -> String? = { [weak self] in
            Self.absoluteWorkspace(self?.model.snapshot(for: host)?.rows.first { $0.name == name }?.workspace)
        }
        pane.browserContext = { LeoEditorAgentContext(host: host, name: name, workspace: rowWorkspace()) }
        let provider = LeoChangesSourceProvider(
            scope: { [weak pane] in
                if let root = pane?.browser.root, let path = root.path { return (root.host, path) }
                return rowWorkspace().map { (host, $0) }
            },
            make: { [weak self] host, directory in
                guard let machines = self?.machines, let runner = try? machines.makeCommandRunner(for: host),
                    let files = try? machines.makeFileAccess(for: host)
                else { return nil }
                let workspace = LeoGitWorkspace(
                    runner: runner, directory: directory, versionCache: machines.gitVersionCache(for: host), files: files,
                    sleep: { try? await Task.sleep(for: $0) })
                return (workspace, files)
            })
        var dependencies = LeoChangesDependencies(
            host: host, source: { provider.source() }, session: reviewSession(for: host, agent: name),
            sleep: { try await Task.sleep(for: $0) },
            agentWorking: Self.agentWorkingFeed(model.$snapshots.eraseToAnyPublisher(), host: host, name: name),
            documentSaves: pane.tabs.store.didSave.eraseToAnyPublisher(),
            teardown: { provider.invalidate() })
        dependencies.isDirty = { [weak pane] in pane?.tabs.store.document(for: $0)?.isDirty == true }
        dependencies.connection = Self.reachabilityFeed(machines.connectionStates, host: host)
        dependencies.hasWorkspace = { [weak pane] in pane?.browser.root?.path != nil || rowWorkspace() != nil }
        dependencies.workspace = Self.workspaceFeed(model.$snapshots.eraseToAnyPublisher(), host: host, name: name)
        return LeoChangesModel(dependencies)
    }

    /// The review every window on this agent shares, made when none is open. Windows match by the
    /// machine's stable key and the agent's name.
    func reviewSession(for host: LeoHostID, agent: String) -> LeoReviewSession {
        _ = queuedReviews  // watching sessions as they are made, before the first one is
        return reviewSessions.session(hostKey: LeoAgentMachineID.id(for: host), agent: agent) {
            makeReviewSession(for: host, agent: agent)
        }
    }

    /// A review session for `agent` on `host`: its draft from disk, sending through the daemon.
    func makeReviewSession(for host: LeoHostID, agent: String) -> LeoReviewSession {
        let hostKey = LeoAgentMachineID.id(for: host)
        let sender = makeAgentMessageSender()
        let target = LeoAgentTarget(machineID: hostKey, machineName: LeoAgentMachineID.name(for: host), agent: agent)
        return LeoReviewSession(
            hostKey: hostKey, agent: agent, drafts: reviewDrafts,
            send: { text in await sender.send(target, text: text) },
            connection: Self.daemonDeliveryFeed(daemonReadiness.eraseToAnyPublisher(), host: host))
    }

    /// Whether `name` on `host` is Working, as the sidebar's snapshots change.
    static func agentWorkingFeed(
        _ snapshots: AnyPublisher<[LeoHostID: LeoSidebarSnapshot], Never>, host: LeoHostID, name: String
    ) -> AnyPublisher<Bool, Never> {
        snapshots
            .map { $0[host]?.rows.first { $0.name == name }?.activity == .working }
            .removeDuplicates().eraseToAnyPublisher()
    }

    /// A folder git can be asked about: absolute, as Files requires (a relative one has no place to be read from).
    static func absoluteWorkspace(_ path: String?) -> String? {
        path.flatMap { $0.hasPrefix("/") ? $0 : nil }
    }

    /// The folder `name` on `host` has reported, as the sidebar's snapshots change.
    static func workspaceFeed(
        _ snapshots: AnyPublisher<[LeoHostID: LeoSidebarSnapshot], Never>, host: LeoHostID, name: String
    ) -> AnyPublisher<String?, Never> {
        snapshots
            .map { absoluteWorkspace($0[host]?.rows.first { $0.name == name }?.workspace) }
            .removeDuplicates().eraseToAnyPublisher()
    }

    /// Whether `host` is reachable, as machine states change: what git and editing need. This Mac is always
    /// reachable: its files and git run in this process, so its daemon dropping says nothing about them.
    static func reachabilityFeed(
        _ states: AnyPublisher<[LeoHostID: LeoHostConnectionState], Never>, host: LeoHostID
    ) -> AnyPublisher<Bool, Never> {
        if host == .local { return Just(true).eraseToAnyPublisher() }
        return states.map { states in if case .connected? = states[host] { true } else { false } }.eraseToAnyPublisher()
    }

    /// Whether the daemon a review goes through for `host` is connected and bound, as it changes: what the
    /// review sender and the queued-review keeper retry on. Unlike `reachabilityFeed` it follows This Mac's
    /// daemon too, and it turns true only once the daemon's clients are bound (the registry's own
    /// `.connected` comes before that), so an attempt at that edge can actually send.
    static func daemonDeliveryFeed(_ ready: AnyPublisher<Set<LeoHostID>, Never>, host: LeoHostID) -> AnyPublisher<Bool, Never> {
        ready.map { $0.contains(host) }.removeDuplicates().eraseToAnyPublisher()
    }
}
