import AppKit
import Combine
import Foundation
import LeoKit

/// The app-side answers `LeoAlertCoordinator` asks, and what a click on a
/// toast or a chat banner does.
extension LeoRuntime {
    static func alertContext(runtime: @escaping @MainActor () -> LeoRuntime?) -> LeoAlertCoordinator.Context {
        LeoAlertCoordinator.Context(
            isEnabled: { runtime()?.attentionNotifications.isEnabled ?? false },
            isLeoFrontmost: { NSApp.isActive },
            canShowToast: { Self.canShowToastNow() },
            isAgentFocused: { agent in
                runtime()?.attachCoordinator.focusedIdentity.map { LeoAgentID(host: $0.host, name: $0.name) } == agent
            },
            isChatVisible: { agent in
                guard NSApp.isActive, let session = Self.keyLeoSession() else { return false }
                return session.shownAgent == agent && session.currentChatLayout.showsChat
            },
            displayName: { id in runtime()?.model.rows.first { $0.id == id }?.displayName },
            isLive: { runtime()?.isFeedLive($0) ?? false })
    }

    /// The machines where presence is announced: a bound, connected daemon
    /// client and a live feed (what `LeoAlertCoordinator` requires, so presence
    /// is never claimed where alerts would be dropped).
    static func presenceHostSet(
        machines: [LeoHostID], hasClient: (LeoHostID) -> Bool, isLive: (LeoHostID) -> Bool
    ) -> Set<LeoHostID> {
        Set(machines.filter { hasClient($0) && isLive($0) })
    }

    static func presenceHosts(
        machines: LeoMachineRegistry, clients: LeoRegistryMachineClients, isLive: @escaping @MainActor (LeoHostID) -> Bool
    ) -> AnyPublisher<Set<LeoHostID>, Never> {
        // The registry's values publish before they change: hop a turn, then read them as they are.
        Publishers.Merge3(
            machines.connectionStates.map { _ in }, machines.$machines.map { _ in }, clients.clientChanges.map { _ in }
        )
        .receive(on: DispatchQueue.main)
        .map { [weak machines, weak clients] in
            MainActor.assumeIsolated {
                presenceHostSet(
                    machines: machines?.machines ?? [], hasClient: { clients?.daemon(for: $0) != nil }, isLive: isLive)
            }
        }
        .removeDuplicates()
        .eraseToAnyPublisher()
    }

    /// The one answer to "is this host live": it has a feed. Alerts and presence both ask it.
    func isFeedLive(_ host: LeoHostID) -> Bool { feeds.contains(host) }

    static func keyLeoSession() -> LeoWindowSession? {
        (NSApp.keyWindow?.windowController as? TerminalController)?.leoSession
    }

    /// A toast has somewhere to appear: the key window is a Leo agent window
    /// that is on screen (not minimized, not covered). Settings or another
    /// Ghostty window key, or no key window, means a banner.
    static func canShowToastNow() -> Bool {
        LeoToastEligibility.canShowToast(
            keyWindow: NSApp.keyWindow, isLeoWindow: { ($0.windowController as? TerminalController)?.leoSession != nil })
    }

    /// A click on a toast.
    func openToastTarget(_ target: LeoToastTarget) {
        switch target {
        case .agent(let id): openAgent(id)
        case .chat(let id): openChat(of: id)
        }
    }

    /// A click on a chat banner. Returns `false` for notifications that aren't Leo's chat ones.
    func openChatNotification(userInfo: [AnyHashable: Any]) -> Bool {
        guard let id = LeoChatNotification.agent(fromUserInfo: userInfo) else { return false }
        NSApp.activate(ignoringOtherApps: true)
        openChat(of: id)
        return true
    }

    /// The "+N more" row: the needs-you Inbox in the front Leo window.
    func openInboxFromToast() {
        guard let session = Self.keyLeoSession() ?? TerminalController.preferredParent?.leoSession else { return }
        session.setSidebarVisible(true)
        session.terminals.selectInbox()
    }

    /// Whether a Leo banner delivered to the foreground app should show: only
    /// when there is no Leo window for a toast to appear in.
    func shouldPresentLeoBanner() -> Bool { alerts.shouldPresentBanner() }

    private func openAgent(_ id: LeoAgentID) {
        let identity = model.rows.first { $0.id == id }?.identity ?? LeoAgentIdentity(host: id.host, name: id.name)
        let request = LeoSurfaceRequest(origin: frontSessionID ?? LeoWindowID(), disposition: frontSessionID == nil ? .window : .content)
        Task { [weak self] in
            guard let self else { return }
            if case .success = await self.attachCoordinator.attach(identity: identity, request: request) {
                self.model.selectAgentRow(id)
            }
        }
    }

    private func openChat(of id: LeoAgentID) {
        guard let row = model.rows.first(where: { $0.id == id }) else { return openAgent(id) }
        guard let window = frontSessionID else { return openAgent(id) }
        registry.showChat(of: row, in: window, model: model)
    }

    private var frontSessionID: LeoWindowID? {
        Self.keyLeoSession()?.id ?? TerminalController.preferredParent?.leoSession?.id
    }
}
