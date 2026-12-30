import Foundation

@testable import Ghostty
@testable import LeoKit

/// The runtime's history wiring around a fake content host.
@MainActor final class LeoHistoryFixture {
    let host = FakeAttachContentHost()
    let coordinator: LeoAttachCoordinator
    let registry = LeoWindowSessionRegistry()
    let model: LeoSidebarModel
    /// The windows stay alive for the test.
    private var windows: [LeoWindowSession] = []

    init(names: [String] = ["a", "b", "c", "d"]) {
        let rows = (names + ["s"]).map { name in
            LeoAgentRow(
                host: .local, name: name, template: nil, status: name == "s" ? .stopped : .running,
                activity: .idle, actionDetail: nil, startedAt: "s")
        }
        model = LeoSidebarModel(snapshot: LeoSidebarSnapshot(rows: rows, connectivity: .connected, generation: 1))
        coordinator = LeoAttachCoordinator(
            host: host, executable: { "/usr/local/bin/leo" }, report: { _ in },
            lifecycleEventHandled: { [host] in host.acknowledge($0) },
            linkStateChanged: { [model] in model.receiveAttachLinks($0) })
        coordinator.onRowShown = { [registry] window, key in registry.rowShown(window, key) }
        coordinator.onRowMoved = { [registry] window, key in registry.rowMoved(window, key) }
        model.attachRequested = { [model, coordinator] row, origin, disposition in
            model.selectAgentRow(row.id)
            Task { await coordinator.attach(identity: row.identity, from: origin, disposition: disposition) }
        }
        model.chatRequested = { [registry, model] row, origin in registry.showChat(of: row, in: origin, model: model) }
        model.focusExistingRequested = { [coordinator] row, origin in coordinator.focusExisting(row.identity, from: origin) }
    }

    func openWindow(files: (any LeoFileAccess)? = nil) -> LeoWindowSession {
        let session = registry.makeSession(defaults: LeoInMemoryDefaults(), makeFileAccess: { host in
            guard let files else { return try LeoWindowSession.noFileAccess(host) }
            return files
        })
        session.history.title = { [model, weak session] item in
            model.historyTitle(of: item, terminals: session?.terminals)
        }
        session.selectedAgent = { [model] in model.actionableSelection?.id }
        session.terminals.showRequested = { [coordinator, id = session.id] surface in
            Task { await coordinator.showTerminal(AttachmentHandle(surfaceID: surface, windowID: id)) }
        }
        windows.append(session)
        return session
    }

    func agent(_ name: String) -> LeoSidebarItemID { .agent(LeoAgentRow.ID(host: .local, name: name)) }

    func identity(_ name: String) -> LeoAgentIdentity { LeoAgentIdentity(host: .local, name: name) }

    /// A click on a running agent's row, once it has landed.
    func click(_ name: String, in window: LeoWindowSession) async {
        model.selectAgentRow(LeoAgentRow.ID(host: .local, name: name))
        window.terminals.select(nil)
        if !coordinator.focusExisting(identity(name), from: window.id) {
            await coordinator.attach(identity: identity(name), from: window.id, disposition: .content)
        }
    }

    @discardableResult
    func newTerminal(in window: LeoWindowSession, disposition: LeoSurfaceDisposition = .content) async -> AttachmentHandle {
        let result = await coordinator.openPlainShell(request: LeoSurfaceRequest(origin: window.id, disposition: disposition))
        guard case .success(let handle) = result else { fatalError("no shell: \(result)") }
        window.terminals.add(handle.surfaceID, title: "zsh")
        window.terminals.select(handle.surfaceID)
        return handle
    }

    /// Moves the position as a landed Back would.
    func goBack(_ window: LeoWindowSession) {
        guard let back = window.back else { return }
        window.history.didShow(back, cause: .history(origin: window.id, .back))
    }
}

extension LeoWindowSession {
    var back: LeoSidebarItemID? { history.buttons.back?.item }
    var forward: LeoSidebarItemID? { history.buttons.forward?.item }
}
