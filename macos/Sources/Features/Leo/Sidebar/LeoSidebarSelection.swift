import Foundation
import LeoKit

/// A dispatch subagent row, on the host whose daemon reported it.
struct LeoDispatchRef: Hashable, Sendable {
    let host: LeoHostID
    let id: String
}

/// A row in a window's sidebar list: an agent (app-wide), one of its
/// attachable dispatches (B-266), or one of this window's terminals
/// (B-057).
enum LeoSidebarItemID: Hashable, Sendable {
    case agent(LeoAgentRow.ID)
    case dispatch(LeoDispatchRef)
    case terminal(UUID)
    /// The pinned Inbox row: the window's content area shows the inbox.
    case inbox
}

extension LeoSidebarItemID {
    /// The row a window shows as `key`; nil for the start screen.
    init?(_ key: LeoRowKey) {
        switch key {
        case .agent(let host, let name, let dispatchID):
            self = dispatchID.map { .dispatch(LeoDispatchRef(host: host, id: $0)) } ?? .agent(LeoAgentID(host: host, name: name))
        case .terminal(let id): self = .terminal(id)
        case .startScreen: return nil
        }
    }
}

/// B-057: one window's sidebar selection, composed from the app-wide agent
/// selection (`LeoSidebarModel.selection`, shared by every window) and the
/// window's own terminal selection (`LeoWindowTerminals.selection`). The
/// Inbox row is the window's own too (`isInboxSelected`) and leaves the
/// agent selection untouched. A selected terminal wins in its window; selecting an agent there clears
/// it. A selected dispatch rides on its parent agent's selection
/// (`LeoSidebarModel.selectedDispatch`), so when it ends the agent is
/// what stays selected. Neither side's storage changes shape, so the shared agent list
/// behaves as before in every window.
@MainActor enum LeoSidebarSelection {
    static func current(model: LeoSidebarModel, terminals: LeoWindowTerminals) -> LeoSidebarItemID? {
        (terminals.isInboxSelected ? LeoSidebarItemID.inbox : nil)
            ?? terminals.selection.map(LeoSidebarItemID.terminal)
            ?? model.selectedDispatch.map(LeoSidebarItemID.dispatch)
            ?? model.selection.map(LeoSidebarItemID.agent)
    }

    /// What the sidebar draws as selected, and steps from: `current`, except
    /// that an open dispatch with no row of its own (its agent is in a grid,
    /// or its subagents are collapsed) is that agent.
    static func drawnItem(model: LeoSidebarModel, terminals: LeoWindowTerminals) -> LeoSidebarItemID? {
        let current = current(model: model, terminals: terminals)
        guard case .dispatch(let ref)? = current, let parent = model.selection else { return current }
        return drawsRow(of: ref, under: parent, model: model) ? current : .agent(parent)
    }

    private static func drawsRow(of ref: LeoDispatchRef, under parent: LeoAgentRow.ID, model: LeoSidebarModel) -> Bool {
        guard let row = model.rows.first(where: { $0.id == parent }),
              model.visibleDispatchRows(for: row).contains(where: { $0.id == ref.id }) else { return false }
        return !model.gridAgentIDs.contains(parent)
    }

    /// Whether a selection the list wrote is applied. A tile agent has no
    /// tagged row, so the list may write nil back right after a click selected
    /// it; that write is not a deselection. While a press on an agent row is
    /// held or dragged (`isPressingAgent`), the list selects the row under the
    /// pointer as it moves; a drag never selects, and a click selects through
    /// the row's own click once the button is up.
    static func shouldApplyListWrite(
        _ written: LeoSidebarItemID?, current: LeoSidebarItemID?, tileAgents: Set<LeoAgentRow.ID>, isPressingAgent: Bool = false
    ) -> Bool {
        guard !isPressingAgent else { return false }
        guard written == nil, case .agent(let id)? = current else { return true }
        return !tileAgents.contains(id)
    }

    /// What the list's selection binding reads: a row that is there, since the
    /// list steps from it and writes nil when its selection has no row.
    static func listSelection(model: LeoSidebarModel, terminals: LeoWindowTerminals) -> LeoSidebarItemID? {
        drawnItem(model: model, terminals: terminals)
    }

    /// The list wrote `written` to its selection binding.
    static func applyListWrite(_ written: LeoSidebarItemID?, model: LeoSidebarModel, terminals: LeoWindowTerminals) {
        // A tile agent has no tagged row, so the list may write nil back
        // right after a click selected it.
        let drawn = drawnItem(model: model, terminals: terminals)
        // Nor is nil a deselection while an agent stands in for its open
        // dispatch: it is the dispatch's row that went.
        guard written != nil || drawn == current(model: model, terminals: terminals) else { return }
        guard shouldApplyListWrite(
            written, current: drawn, tileAgents: model.gridAgentIDs, isPressingAgent: model.dragController.isPressing
        ) else { return }
        select(written, model: model, terminals: terminals)
    }

    /// The list's own selection change (click, arrow keys): selects only,
    /// never shows.
    static func select(_ item: LeoSidebarItemID?, model: LeoSidebarModel, terminals: LeoWindowTerminals) {
        switch item {
        case .inbox:
            terminals.selectInbox()
        case .terminal(let id):
            terminals.select(id)
        case .agent(let id):
            terminals.select(nil)
            model.userSelected(id)
        case .dispatch(let ref):
            terminals.select(nil)
            model.userSelectedDispatch(ref)
        case nil:
            terminals.select(nil)
            model.userSelected(nil)
        }
    }

    /// Whether this window's content area shows the selected agent: not
    /// while it shows one of its terminals or the Inbox, which leave the
    /// agent selection intact. Everything that reads "the agent shown"
    /// (toolbar, capsule, menus, view switch) goes through this.
    static func showsSelectedAgent(terminals: LeoWindowTerminals) -> Bool {
        terminals.selection == nil && !terminals.isInboxSelected
    }

    /// The agent row this window's content area shows, if any.
    static func shownRow(model: LeoSidebarModel, terminals: LeoWindowTerminals) -> LeoAgentRow? {
        showsSelectedAgent(terminals: terminals) ? model.actionableSelection : nil
    }

    /// The agent this window's content area shows lives on a machine that is disconnected.
    static func isShownAgentDisconnected(model: LeoSidebarModel, terminals: LeoWindowTerminals) -> Bool {
        guard showsSelectedAgent(terminals: terminals), let row = model.selectedRow else { return false }
        return model.isDisconnected(row.host)
    }

    /// The agent the bottom pane shows (plugin slots, the agent's shell):
    /// the selected row, while this window's content area shows it.
    static func shownPaneAgent(model: LeoSidebarModel, terminals: LeoWindowTerminals) -> LeoAgentPaneAgent? {
        guard showsSelectedAgent(terminals: terminals) else { return nil }
        return model.selectedRow.flatMap {
            $0.movedTo == nil
                ? LeoAgentPaneAgent(ref: LeoPluginAgentRef(machine: $0.host.displayName, name: $0.name), identity: $0.identity)
                : nil
        }
    }

    /// Return on the list: the same as clicking the selected row.
    static func activate(model: LeoSidebarModel, terminals: LeoWindowTerminals, from origin: LeoWindowID) {
        guard !terminals.isInboxSelected else { return }
        guard let terminal = terminals.selection else { return model.activateSelection(from: origin) }
        terminals.activate(terminal)
    }

    /// Whether Return has a row to act on.
    static func canActivate(model: LeoSidebarModel, terminals: LeoWindowTerminals) -> Bool {
        !terminals.isInboxSelected && (terminals.selection != nil || model.actionableSelection != nil)
    }
}
