import Combine
import Foundation
import LeoKit

extension LeoRuntime {
    /// The Changes review for an agent row; nil for a terminal, the start screen and a dispatch
    /// (a dispatch can't receive a review message). The git workspace is built when the model first
    /// asks, with its own file access for untracked files, and rebuilt if its connection drops.
    func makeChangesModel(for key: LeoRowKey, pane: LeoRowPane) -> LeoChangesModel? {
        guard case .agent(let host, let name, let dispatchID) = key, dispatchID == nil else { return nil }
        let provider = LeoChangesSourceProvider(
            scope: { [weak pane] in
                guard let root = pane?.browser.root, let path = root.path else { return nil }
                return (root.host, path)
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
        let hostKey = LeoAgentMachineID.id(for: host)
        let session = reviewSessions.session(hostKey: hostKey, agent: name) {
            let sender = makeAgentMessageSender()
            let target = LeoAgentTarget(machineID: hostKey, machineName: LeoAgentMachineID.name(for: host), agent: name)
            return LeoReviewSession(
                hostKey: hostKey, agent: name,
                drafts: LeoReviewDraftStore.live(bundleID: Bundle.main.bundleIdentifier ?? "studio.blackpaw.leo.macos"),
                send: { text in await sender.send(target, text: text) },
                connection: machines.connectionStates
                    .map { states in if case .connected? = states[host] { true } else { false } }
                    .eraseToAnyPublisher())
        }
        let dependencies = LeoChangesDependencies(
            host: host, source: { provider.source() }, session: session,
            sleep: { try await Task.sleep(for: $0) },
            agentWorking: self.model.$snapshots
                .map { $0[host]?.rows.first { $0.name == name }?.activity == .working }
                .removeDuplicates().eraseToAnyPublisher(),
            documentSaves: pane.tabs.store.didSave.eraseToAnyPublisher(),
            teardown: { provider.invalidate() })
        return LeoChangesModel(dependencies)
    }
}
