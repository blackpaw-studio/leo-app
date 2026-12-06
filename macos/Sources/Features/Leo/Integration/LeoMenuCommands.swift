import Foundation
import LeoKit

/// Pure decision logic backing the top-level "Agents" menu (and the two
/// Leo entries that remain in "View"): whether each command should be
/// enabled, and what a state-reflecting title should read, given only the
/// session/selection state. Deliberately AppKit-free so it is testable
/// without a window, a menu, or a `TerminalController`.
enum LeoMenuCommands {
    /// State needed to decide whether an agent-scoped command (Attach,
    /// Start, Stop, ...) is enabled: whether a Leo window session exists,
    /// and -- when one does -- the row-status-derived availability of
    /// whatever is currently *selected* in the sidebar. `nil` availability
    /// means nothing is selected.
    struct AgentContext {
        let hasLeoSession: Bool
        let availability: LeoRowActionAvailability?
        /// B-324: the selected agent's daemon has `agent_move`. True with no
        /// selection (nothing to blame); false hides Move To, Copy To and Duplicate….
        var movesSupported = true
    }

    /// HIG: a Show/Hide title pair, not a checkmark, is the convention for
    /// a menu item that toggles a panel's visibility.
    static func sidebarToggleTitle(hasLeoSession: Bool, isSidebarVisible: Bool) -> String {
        hasLeoSession && isSidebarVisible ? "Hide Agents Sidebar" : "Show Agents Sidebar"
    }

    /// Hide is always there; Show isn't while showing the sidebar would
    /// take the terminal under its floor beside a side pane (D-059) --
    /// disabled, so ⌘⇧L gives the system beep.
    static func canToggleSidebar(hasLeoSession: Bool, isSidebarVisible: Bool = false, showingSqueezesTerminal: Bool = false) -> Bool {
        hasLeoSession && (isSidebarVisible || !showingSqueezesTerminal)
    }

    /// What the sidebar toggle reads: the Agents menu item and the toolbar
    /// button both take this, so their title and enabled state stay one.
    struct SidebarToggleState: Equatable {
        let title: String
        let isEnabled: Bool
    }

    static func sidebarToggle(hasLeoSession: Bool, isSidebarVisible: Bool, showingSqueezesTerminal: Bool) -> SidebarToggleState {
        SidebarToggleState(
            title: sidebarToggleTitle(hasLeoSession: hasLeoSession, isSidebarVisible: isSidebarVisible),
            isEnabled: canToggleSidebar(
                hasLeoSession: hasLeoSession, isSidebarVisible: isSidebarVisible, showingSqueezesTerminal: showingSqueezesTerminal))
    }

    /// Find Agent… shows a hidden sidebar, so it's gated like Show.
    static func canFindAgent(hasLeoSession: Bool, isSidebarVisible: Bool, showingSqueezesTerminal: Bool) -> Bool {
        canToggleSidebar(hasLeoSession: hasLeoSession, isSidebarVisible: isSidebarVisible, showingSqueezesTerminal: showingSqueezesTerminal)
    }

    static func canCreateAgent(hasLeoSession: Bool) -> Bool { hasLeoSession }

    static func canAttach(_ context: AgentContext) -> Bool { enabled(context) { $0.attach } }
    static func canStart(_ context: AgentContext) -> Bool { enabled(context) { $0.start } }
    static func canStop(_ context: AgentContext) -> Bool { enabled(context) { $0.stop } }
    static func canRestart(_ context: AgentContext) -> Bool { enabled(context) { $0.restart } }
    static func canSetTemplate(_ context: AgentContext) -> Bool { enabled(context) { $0.setTemplate } }
    /// B-335: the two environment submenu parents follow Set Template.
    static func canSetEnvironments(_ context: AgentContext) -> Bool { canSetTemplate(context) }
    static func canSwitchEnvironment(_ context: AgentContext) -> Bool { canSetTemplate(context) }
    static func canRename(_ context: AgentContext) -> Bool { enabled(context) { $0.rename } }
    static func canViewLogs(_ context: AgentContext) -> Bool { enabled(context) { $0.logs } }
    static func canDelete(_ context: AgentContext) -> Bool { enabled(context) { $0.delete } }
    static func canMove(_ context: AgentContext) -> Bool { context.movesSupported && enabled(context) { $0.move } }
    static func canCopy(_ context: AgentContext) -> Bool { context.movesSupported && enabled(context) { $0.copy } }
    static func canDuplicate(_ context: AgentContext) -> Bool { context.movesSupported && enabled(context) { $0.duplicate } }
    static func showsMoveItems(_ context: AgentContext) -> Bool { context.movesSupported }

    /// A menu item's hidden and enabled state.
    struct ItemState: Equatable {
        let isHidden: Bool
        let isEnabled: Bool
    }

    /// Agents ▸ Pin Agent / Unpin Agent (⌥⌘P) on the selected row (B-010): the local pin, only on a host with no sections.
    static func pinItemState(hostHasSections: Bool, canTogglePin: Bool) -> ItemState {
        ItemState(isHidden: hostHasSections, isEnabled: !hostHasSections && canTogglePin)
    }

    /// Move to Section ▸: only on a host with sections.
    static func moveToSectionItemState(hostHasSections: Bool, canMove: Bool) -> ItemState {
        ItemState(isHidden: !hostHasSections, isEnabled: hostHasSections && canMove)
    }

    /// Agents ▸ Make Focus Agent: only where the selected agent is in a Focus section and isn't its focus.
    static func makeFocusItemState(canMakeFocus: Bool) -> ItemState {
        ItemState(isHidden: !canMakeFocus, isEnabled: canMakeFocus)
    }

    /// The Agents menu's and the row menu's section submenu, on a host with sections.
    static let moveToSectionTitle = "Move to Section"

    static func pinToggleTitle(isPinned: Bool) -> String { isPinned ? "Unpin Agent" : "Pin Agent" }

    /// View ▸ Hide Subagents / Show Subagents (⌥⌘S, B-331): a Show/Hide
    /// title pair, like the sidebar's.
    static func hideSubagentsTitle(isHidden: Bool) -> String { isHidden ? "Show Subagents" : "Hide Subagents" }

    /// View ▸ Previous Image / Next Image (←/→, B-441): enabled exactly where
    /// the arrow keys step (the full-window viewer, outside a field editor),
    /// and only with an image in that direction -- the gallery stops at its ends.
    static func canStepImage(
        _ delta: Int, isFullWindow: Bool, position: LeoChatViewerModel.GalleryPosition?, isFieldEditor: Bool
    ) -> Bool {
        guard isFullWindow, !isFieldEditor, let position else { return false }
        return (0..<position.count).contains(position.index + delta)
    }

    /// View ▸ Dock Focused Pane Right / Below (B-439): enabled while Browser
    /// or Files has focus, with the pane's edge now checked (choosing it
    /// does nothing). Off in the IDE layouts, which place Files themselves.
    static func dockFocusedPaneItem(
        _ edge: LeoDockEdge, focused: LeoDockPane?, layout: LeoPaneDockLayout, placement: LeoIDEPlacement = .classic
    ) -> (isEnabled: Bool, isChecked: Bool) {
        guard let focused, !placement.isIDE else { return (false, false) }
        return (true, layout.edge(of: focused) == edge)
    }

    static func canTogglePin(_ context: AgentContext) -> Bool { context.hasLeoSession && context.availability != nil }

    static func canJumpToNextNeedingAttention(hasLeoSession: Bool, hasTarget: Bool) -> Bool { hasLeoSession && hasTarget }

    /// Agents ▸ Reconnect (⇧⌘R): the sidebar's Retry, whenever the
    /// sidebar offers one and it isn't already running.
    static func canReconnect(hasLeoSession: Bool, connectivity: LeoConnectivity) -> Bool {
        guard hasLeoSession else { return false }
        switch connectivity {
        case .disconnected(_, let isRetrying): return !isRetrying
        case .failed: return true
        case .loading, .connected: return false
        }
    }

    /// Q7: ⇧⌘R with several machines, offered while any of them would be
    /// reconnected.
    static func canReconnect(hasLeoSession: Bool, machines: [(host: LeoHostID, connectivity: LeoConnectivity)]) -> Bool {
        hasLeoSession && !machinesToReconnect(machines).isEmpty
    }

    /// The machines ⇧⌘R reconnects: every one that isn't connected, in
    /// order, including one still connecting -- but not one whose Retry is
    /// already in flight.
    static func machinesToReconnect(_ machines: [(host: LeoHostID, connectivity: LeoConnectivity)]) -> [LeoHostID] {
        machines.filter { machine in
            machine.connectivity == .loading || canReconnect(hasLeoSession: true, connectivity: machine.connectivity)
        }.map(\.host)
    }

    private static func enabled(_ context: AgentContext, _ pick: (LeoRowActionAvailability) -> Bool) -> Bool {
        guard context.hasLeoSession, let availability = context.availability else { return false }
        return pick(availability)
    }
}
