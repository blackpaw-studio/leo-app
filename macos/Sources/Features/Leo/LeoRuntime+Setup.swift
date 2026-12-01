import AppKit
import LeoKit

extension LeoRuntime {
    /// Opens and selects an agent first-run setup just spawned on this Mac,
    /// the way a notification click does.
    func openSpawnedAgent(_ agent: LeoAgent) {
        let identity = LeoAgentIdentity(host: .local, name: agent.name)
        let origin = (NSApp.keyWindow?.windowController as? TerminalController)?.leoSession?.id
            ?? TerminalController.preferredParent?.leoSession?.id
        let request = LeoSurfaceRequest(origin: origin ?? LeoWindowID(), disposition: origin == nil ? .window : .content)
        Task { [weak self] in
            guard let self else { return }
            if case .success = await attachCoordinator.attach(identity: identity, request: request) {
                model.selectAgentRow(LeoAgentRow.ID(host: .local, name: agent.name))
            }
        }
    }
}
