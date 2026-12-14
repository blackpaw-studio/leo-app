import AppKit
import Foundation
import LeoKit

/// Attention-model hooks on the runtime: focus identity into the feed's
/// reducer, and Agents ▸ Jump to Next Needing Attention.
extension LeoRuntime {
    /// Focus identity comes only from `LeoAttachCoordinator`'s
    /// handle -> identity map, never from titles or sidebar selection.
    /// Changes reach the feed in order, so it ends on the latest one.
    func focusedAgentChanged(_ identity: LeoAgentIdentity?) {
        let id = identity.map { LeoAgentRow.ID(host: $0.host, name: $0.name) }
        focusedAgentRelay.send(id)
        // Looking at an agent's terminal counts as seeing what it finished.
        if let id {
            inbox.agentOpened(id)
            alerts.agentFocused(id)
        }
    }

    /// The row Jump would attach to: unfiltered sidebar order (pinned
    /// first, collapsed sections included), after the focused agent (else
    /// the selection), skipping the focused agent and any agent whose
    /// machine is disconnected.
    var nextAttentionTarget: LeoAgentRow? {
        let rows = model.orderedRows.filter { !model.isDisconnected($0.host) }
        let focused = attachCoordinator.focusedIdentity.map { LeoAgentRow.ID(host: $0.host, name: $0.name) }
        let target = LeoAttentionNavigation.next(
            in: rows.map(\.id),
            needing: LeoAttentionNavigation.needing(rows),
            focused: focused,
            selected: model.selection
        )
        return rows.first { $0.id == target }
    }

    /// Reveals `session`'s sidebar, clears a filter that would hide the
    /// target, expands its collapsed section, and shows it in this window's
    /// content area (or brings forward the window already showing it). The selection
    /// moves only once the attach succeeds.
    func jumpToNextNeedingAttention(from session: LeoWindowSession) {
        guard let row = nextAttentionTarget else { return }
        session.setSidebarVisible(true)
        if LeoAttentionNavigation.filterHides(row, query: model.query) { model.query = "" }
        model.reveal(row.id)
        let request = LeoSurfaceRequest(origin: session.id, disposition: .content)
        Task { [weak self] in
            guard let self else { return }
            if case .success = await self.attachCoordinator.attach(identity: row.identity, request: request) {
                self.model.selectAgentRow(row.id)
            }
        }
    }
}

// MARK: Notifications

extension LeoRuntime {
    func attentionTransitionsCommitted(_ transitions: [LeoAttentionTransition]) {
        inbox.transitionsCommitted(transitions)
        let displayNames = Dictionary(model.rows.map { ($0.id, $0.displayName) }, uniquingKeysWith: { first, _ in first })
        Task { [alerts] in await alerts.attention(transitions, displayNames: displayNames) }
    }

    /// Handles a click on one of our notifications (attach or focus the
    /// agent). Returns `false` for notifications that aren't Leo's.
    func openAttentionNotification(userInfo: [AnyHashable: Any]) -> Bool {
        guard let id = LeoAttentionNotification.agent(fromUserInfo: userInfo) else { return false }
        let identity = model.rows.first { $0.id == id }?.identity ?? LeoAgentIdentity(host: id.host, name: id.name)
        let origin = (NSApp.keyWindow?.windowController as? TerminalController)?.leoSession?.id
            ?? TerminalController.preferredParent?.leoSession?.id
        let request = LeoSurfaceRequest(origin: origin ?? LeoWindowID(), disposition: origin == nil ? .window : .content)
        NSApp.activate(ignoringOtherApps: true)
        Task { [weak self] in
            guard let self else { return }
            if case .success = await self.attachCoordinator.attach(identity: identity, request: request) {
                self.model.selectAgentRow(id)
            }
        }
        return true
    }

    /// Agents ▸ Agent Notifications…: a sheet to turn notifications on
    /// (requesting permission only then) or off.
    func presentAttentionNotificationSettings(for window: NSWindow?) {
        let alert = NSAlert()
        let isEnabled = attentionNotifications.isEnabled
        alert.messageText = isEnabled ? "Agent Notifications Are On" : "Turn On Agent Notifications?"
        alert.informativeText = "Leo notifies you when an agent you aren't looking at needs your input or finishes. "
            + "Notifications follow your Focus settings."
        alert.addButton(withTitle: isEnabled ? "Turn Off" : "Turn On")
        alert.addButton(withTitle: "Cancel")
        let apply: (NSApplication.ModalResponse) -> Void = { [attentionNotifications] response in
            guard response == .alertFirstButtonReturn else { return }
            if isEnabled {
                attentionNotifications.disable()
            } else {
                Task { await attentionNotifications.enable() }
            }
        }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: apply)
        } else {
            apply(alert.runModal())
        }
    }

    static func presentNotificationsDeniedInstructions() {
        let alert = NSAlert()
        alert.messageText = "Notifications Are Off for Leo"
        alert.informativeText = "To get agent notifications, allow notifications for Leo in "
            + "System Settings > Notifications, then choose Agents > Agent Notifications… again."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

extension LeoRuntime {
    /// What the inbox shown in `session`'s window can do: Go to Agent selects
    /// and clicks the agent's row there (leaving the inbox); Open Chat shows
    /// its chat; the empty state counts the agents that are working.
    func inboxActions(for session: LeoWindowSession) -> LeoInboxActions {
        LeoInboxActions(
            goToAgent: { [weak self, weak session] id in
                guard let self, let session, let row = model.rows.first(where: { $0.id == id }) else { return }
                LeoSidebarSelection.select(.agent(id), model: model, terminals: session.terminals)
                model.rowClicked(row, from: session.id)
            },
            openChat: { [weak self, weak session] id in
                guard let self, let session, let row = model.rows.first(where: { $0.id == id }) else { return }
                registry.showChat(of: row, in: session.id, model: model)
            },
            runningCount: { [weak self] in
                self?.model.rows.filter { $0.attentionSignal?.state == .working || $0.activity == .working }.count ?? 0
            }
        )
    }
}
