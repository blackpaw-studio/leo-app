import AppKit
import SwiftUI
import LeoKit

enum LeoAttachActivation {
    static func disposition(for modifierFlags: NSEvent.ModifierFlags) -> AttachDisposition {
        modifierFlags.contains(.option) ? .newWindow : .content
    }

    static func activate(
        row: LeoAgentRow,
        modifierFlags: NSEvent.ModifierFlags,
        attach: (LeoAgentRow, AttachDisposition) -> Void
    ) {
        attach(row, disposition(for: modifierFlags))
    }
}

struct LeoRowActionAvailability {
    let start: Bool
    let stop: Bool
    let restart: Bool
    let setTemplate: Bool
    let rename: Bool
    let delete: Bool
    let attach: Bool
    let logs: Bool
    /// B-176: a worktree branch needs the agent's GitHub owner/repo; the
    /// agent's own status doesn't matter.
    let newWorktree: Bool
    /// B-324: the agent moved to another host; this row is its dormant record.
    let isMoved: Bool
    let move: Bool
    let copy: Bool
    let duplicate: Bool
    /// B-382: the row lists a task, so "Show Tasks" opens its popover (the
    /// VoiceOver action's condition).
    let showTasks: Bool

    init(status: LeoAgentStatus, isPending: Bool, repo: String? = nil, movedTo: String? = nil, hasTasks: Bool = false) {
        showTasks = hasTasks
        newWorktree = SpawnValidation.ownerRepo(repo) != nil
        isMoved = movedTo != nil
        let editable = !isPending && (status == .stopped || status == .running)
        // A moved agent lives on its new host: only Delete and View Logs stay.
        let live = editable && movedTo == nil
        start = !isPending && status == .stopped && movedTo == nil
        stop = !isPending && status == .running
        restart = !isPending && status == .running
        setTemplate = live
        rename = live
        delete = editable
        attach = !isPending && movedTo == nil
        logs = !isPending
        move = live
        copy = live
        duplicate = live
    }
}

enum LeoDeleteActionState {
    static func canStopFirst(errorCode: String?) -> Bool {
        errorCode == "agent_still_running"
    }
}

struct LeoDeleteSheetActionAvailability {
    let delete: Bool
    let stopFirst: Bool

    init(row: LeoRowActionAvailability, errorCode: String?) {
        delete = row.delete
        stopFirst = row.stop && LeoDeleteActionState.canStopFirst(errorCode: errorCode)
    }
}

/// An agent's context menu. A list row shows its own through the list; a grid
/// member shares its list row with the others, so it claims its own secondary
/// clicks (`LeoSecondaryClickMenu`, B-504).
private struct LeoAgentMenuModifier: ViewModifier {
    let isGridMember: Bool
    let nodes: () -> [LeoMenuNode]
    @Environment(\.leoDispatchPopover) private var dispatchPopover

    @ViewBuilder func body(content: Content) -> some View {
        if isGridMember {
            content.overlay { LeoSecondaryClickMenu(nodes: nodes, willOpen: { dispatchPopover?.dismiss() }).accessibilityHidden(true) }
        } else {
            content.contextMenu { LeoMenuNodesView(nodes: nodes) }
        }
    }
}

struct LeoAgentRowView: View {
    /// Rows and compact rows are list rows; the others are views inside a
    /// grid section's one list row.
    enum Presentation: Equatable {
        case row
        case compact
        case tile
        /// A Focus section's smaller tile.
        case helperTile
        case chip
        /// A Focus section's card.
        case card

        /// Whether the agent is one view among several in a grid section's list row.
        var isGridMember: Bool { self != .row && self != .compact }
    }

    let row: LeoAgentRow
    let isSelected: Bool
    let attach: (LeoAgentRow, AttachDisposition) -> Void
    /// A click (the event's modifiers, click count): see
    /// `LeoSidebarModel.rowClicked`.
    let click: (NSEvent.ModifierFlags, Int) -> Void
    @ObservedObject var actions: LeoAgentActions
    let error: String?
    let errorCode: String?
    /// Name characters the search query matched, drawn bold (B-009).
    var nameHighlights: [Int] = []
    /// Whether the row is in the Pinned section, and the toggle (B-010).
    var isPinned = false
    var togglePin: () -> Void = {}
    /// The host's daemon sections; nil (an older daemon) keeps Pin/Unpin.
    var sectionLayout: LeoSectionLayout?
    var sectionActions = LeoSectionMenuActions()
    /// Opens the New Agent sheet in worktree mode for this row (B-176). The
    /// sheet lives on the sidebar, so it outlives this row re-sorting or
    /// being filtered out.
    var newWorktreeAgent: () -> Void = {}
    /// B-283: the row's host advertised `agent_environments`.
    var environmentsSupported = false
    /// The row's host advertised `agent_appearance`.
    var appearanceSupported = false
    /// B-324: the row's host advertised `agent_move`.
    var movesSupported = false
    /// Whether the row sits in the Working section (grouped by attention).
    var inWorkingSection = false
    /// Unread chat messages from the agent.
    var unreadCount = 0
    /// B-331: the dispatch rows' collapse, for a row that has any.
    var subagents: LeoAgentRowContent.Subagents?
    /// A grid member's dispatch count; rows list the dispatches themselves.
    var dispatchCount: LeoDispatchCount?
    /// How the agent is drawn (its section's style); the click, menu and sheets
    /// are the row's whichever it is.
    var presentation = Presentation.row
    /// What dragging the row moves; nil when it can't be dragged (no daemon
    /// sections, or the filter is on).
    var dragSource: LeoSidebarDragSource?
    @Environment(\.leoPluginSurfaces) private var pluginSurfaces
    @State private var showingTasks = false
    @State private var showingRename = false
    @State private var showingDelete = false
    @State private var showingAppearance = false

    private var availability: LeoRowActionAvailability {
        LeoRowActionAvailability(
            status: row.status, isPending: actions.pendingActions.contains(row.id), repo: row.repo, movedTo: row.movedTo,
            hasTasks: task != nil)
    }

    /// The row's task summary, for the VoiceOver value and action.
    private var task: LeoTaskRowSummary? { LeoAgentRowPresentation(row: row, error: error).task }

    @ViewBuilder private var rowContent: some View {
        switch presentation {
        case .tile:
            LeoAgentTileView(row: row, error: error, isSelected: isSelected, unreadCount: unreadCount, dispatchCount: dispatchCount)
        case .helperTile:
            LeoAgentTileView(
                row: row, error: error, isSelected: isSelected, unreadCount: unreadCount,
                size: LeoAgentTileMetrics.helperSize, dispatchCount: dispatchCount
            )
        case .chip:
            LeoAgentChipView(row: row, error: error, isSelected: isSelected, unreadCount: unreadCount, dispatchCount: dispatchCount)
        case .card:
            LeoFocusCardView(row: row, error: error, isSelected: isSelected, unreadCount: unreadCount, dispatchCount: dispatchCount)
        case .row, .compact:
            LeoAgentRowContent(
                row: row, error: error, moveStage: actions.moveStages[row.id], isSelected: isSelected, isPending: actions.pendingActions.contains(row.id),
                nameHighlights: nameHighlights, inWorkingSection: inWorkingSection, unreadCount: unreadCount,
                isCompact: presentation == .compact, subagents: subagents, dismissTask: { actions.dismissTask(host: row.host, agent: row.name, id: $0.id) },
                showingTasks: $showingTasks
            )
        }
    }

    var body: some View {
        rowContent
        .contentShape(Rectangle())
        // The whole row is the target, like Finder or Mail (B-049);
        // there's no per-row button to aim for. Not tap gestures:
        // those miss clicks in a window that isn't key (a ⌘-click on
        // a background window), and the catcher reads the click's
        // own modifiers and count, so a double-click is the second
        // click (B-048). It never takes the click from the list's
        // own selection.
        // A row that drags owns its presses (`LeoSidebarDragHandle`); its
        // clicks reach `click` the same way.
        .background {
            if let dragSource {
                LeoSidebarDragHandle(
                    source: dragSource, click: click,
                    trailingExclusion: subagents == nil ? 0 : LeoAgentRowMetrics.disclosureTrailingEdge,
                    trailingExclusionHeight: LeoAgentRowMetrics.disclosureTrailingHeight
                ).accessibilityHidden(true)
            } else {
                LeoRowClickCatcher(
                    identity: row.id, onClick: click,
                    trailingExclusion: subagents == nil ? 0 : LeoAgentRowMetrics.disclosureTrailingEdge,
                    trailingExclusionHeight: LeoAgentRowMetrics.disclosureTrailingHeight
                ).accessibilityHidden(true)
            }
        }
        // One element per row: the name's label (name, state), then the
        // detail and time. There's no button in the row to press, so the
        // row itself is the press.
        .accessibilityElement(children: .combine)
        .accessibilityAction { LeoRowAccessibility.press(click) }
        .accessibilityAction(named: LeoRowAccessibility.pressName) { LeoRowAccessibility.press(click) }
        .modifier(SubagentsAccessibilityAction(subagents: subagents))
        .modifier(DispatchesAccessibilityAction(agent: row.id, isOffered: dispatchCount?.badge != nil))
        .modifier(TaskAccessibility(task: task, speaksValue: !presentation.isGridMember, showTasks: { showingTasks = true }))
        // The popover lists the agent's tasks: with none to list (all gone, or
        // hidden while it needs input) it closes, and stays closed when the
        // next task starts.
        .onChange(of: task == nil) { if $0 { showingTasks = false } }
        .modifier(LeoAgentMenuModifier(isGridMember: presentation.isGridMember, nodes: { menuNodes }))
        .sheet(isPresented: $showingRename) { LeoRenameAgentSheet(row: row, actions: actions) }
        .popover(isPresented: $showingAppearance, arrowEdge: .trailing) {
            LeoAgentAppearancePopover(row: row, client: actions.appearanceClient(for: row.host)) { editAppearanceRules() }
        }
        .sheet(isPresented: $showingDelete) {
            LeoDeleteAgentSheet(row: row, actions: actions, error: error, errorCode: errorCode)
        }
    }

    /// The agent's context menu, as data: the one source `LeoMenuNodesView`
    /// draws for list rows and 14.4+ tiles, and `LeoMenuNode.makeMenu` for
    /// tiles on macOS 13.0–14.3 (B-512).
    private var menuNodes: [LeoMenuNode] {
        var nodes: [LeoMenuNode] = [
            .action(title: "Attach", isEnabled: availability.attach) {
                LeoAttachActivation.activate(row: row, modifierFlags: NSEvent.modifierFlags, attach: attach)
            },
            // D-104: ⌘-click's new window, for the mouse user who doesn't know it.
            .action(title: "Open in New Window", isEnabled: availability.attach) { attach(row, .newWindow) },
        ]
        // B-382: the mouse route to the Tasks popover for every task set,
        // including a row whose line 2 an error or warning has taken.
        if availability.showTasks {
            nodes.append(.action(title: TaskAccessibility.actionName) { showingTasks = true })
        }
        nodes += [
            .action(title: "New Agent in Worktree…", isEnabled: availability.newWorktree, perform: newWorktreeAgent),
            .action(title: "Start", isEnabled: availability.start) { actions.start(row) },
            .action(title: "Stop", isEnabled: availability.stop) { actions.stop(row) },
            .action(title: "Restart", isEnabled: availability.restart) { actions.restart(row) },
            // B-054: reads the list `actions` prefetched on host selection. A
            // per-row fetch started from inside the context menu could only
            // land after the menu was already built, so the first open was empty.
            .submenu(title: "Set Template", isEnabled: availability.setTemplate, items: templateNodes),
        ]
        if environmentsSupported {
            nodes += [
                .submenu(title: LeoEnvironmentMenu.title, isEnabled: availability.setTemplate, items: environmentNodes),
                .submenu(title: LeoEnvironmentSwitchMenu.title, isEnabled: availability.setTemplate, items: switchNodes),
            ]
        }
        if movesSupported {
            nodes += [
                .submenu(title: LeoMoveMenu.moveTitle, isEnabled: availability.move, items: destinationNodes { host in
                    LeoMoveFlow.move(row, to: host, actions: actions, in: NSApp.keyWindow)
                }),
                .submenu(title: LeoMoveMenu.copyTitle, isEnabled: availability.copy, items: destinationNodes { host in
                    LeoMoveFlow.copy(row, to: host, actions: actions, in: NSApp.keyWindow)
                }),
                .action(title: LeoMoveMenu.duplicateTitle, isEnabled: availability.duplicate) {
                    LeoMoveFlow.copy(row, to: nil, actions: actions, in: NSApp.keyWindow)
                },
            ]
        }
        if appearanceSupported {
            nodes.append(.action(title: "Appearance…") { showingAppearance = true })
        }
        nodes += [
            .action(title: "Rename…", isEnabled: availability.rename) { showingRename = true },
            .action(title: "View Logs", isEnabled: availability.logs) { viewLogs() },
            .action(title: "Browse Files") { browseFiles() },
            .action(
                title: "Reveal Workspace in Finder",
                isEnabled: LeoAgentTitleMenuItems.canRevealWorkspace(
                    host: row.host, workspace: row.workspace, fileExists: LeoWorkspaceActions.live.fileExists)
            ) { LeoWorkspaceActions.live.reveal(host: row.host, workspace: row.workspace) },
            .action(title: "Copy Workspace Path", isEnabled: !(row.workspace?.isEmpty ?? true)) {
                LeoWorkspaceActions.live.copyPath(workspace: row.workspace)
            },
            .action(title: "Open Browser") { openBrowser() },
        ]
        nodes += pluginViewNodes
        nodes += sectionNodes
        nodes += [.separator, .action(title: "Delete…", isEnabled: availability.delete, isDestructive: true) { showingDelete = true }]
        return nodes
    }

    /// Plugin views, next to Browse Files and Open Browser: one per view of every plugin that is on.
    private var pluginViewNodes: [LeoMenuNode] {
        guard row.movedTo == nil, let surfaces = pluginSurfaces else { return [] }
        return surfaces.viewEntries().map { entry in
            .action(title: entry.title, symbol: entry.sfSymbol, help: entry.pluginName) { openPluginView(entry) }
        }
    }

    /// Move to Section ▸ (the host has sections), else Pin/Unpin.
    private var sectionNodes: [LeoMenuNode] {
        let items = LeoSectionMenu.items(layout: sectionLayout, agent: row.name, isPinned: isPinned)
        guard sectionLayout != nil else {
            return [.action(title: LeoMenuCommands.pinToggleTitle(isPinned: isPinned), perform: togglePin)]
        }
        let makeFocus: [LeoMenuNode] = items.contains(.makeFocus)
            ? [.action(title: "Make Focus Agent", perform: sectionActions.makeFocus)] : []
        let moves = items.filter { $0 != .makeFocus }.flatMap(sectionItemNodes)
        return makeFocus + [.submenu(title: LeoMenuCommands.moveToSectionTitle, items: moves)]
    }

    private func sectionItemNodes(_ item: LeoSectionMenu.Item) -> [LeoMenuNode] {
        switch item {
        case .section(let id, let name, let isCurrent):
            [.action(title: name, isEnabled: item.isEnabled, checked: isCurrent) { sectionActions.move(id) }]
        case .newSection:
            [.separator, .action(title: "New Section…", perform: sectionActions.create)]
        case .removeFromSection:
            [.action(title: "Remove from Section", perform: sectionActions.remove)]
        case .pin, .makeFocus:
            []
        }
    }

    /// B-324: the host's move destinations, read from the list `actions`
    /// prefetched on connect, like the templates.
    private func destinationNodes(_ choose: @escaping (String) -> Void) -> [LeoMenuNode] {
        LeoMoveMenu.entries(actions.moveDestinations(for: row.host)).map { entry in
            switch entry {
            case .placeholder(let title): .label(title)
            case .host(let host): .action(title: host) { choose(host) }
            }
        }
    }

    private var templateNodes: [LeoMenuNode] {
        switch actions.templateList(for: row.host) {
        case .loading:
            [.label("Loading Templates…")]
        case .failed(let message):
            [.label("Templates unavailable: \(message)")]
        case .loaded(let templates) where templates.isEmpty:
            [.label("No Templates")]
        case .loaded(let templates):
            templates.map { template in
                .action(title: template.name, checked: template.name == row.template) {
                    actions.setTemplate(row, template: template.name)
                }
            }
        }
    }

    /// B-283: built from the same entries as the Agent menu's submenu.
    private var environmentNodes: [LeoMenuNode] {
        LeoEnvironmentMenu.entries(catalog: actions.environmentCatalog(for: row.host), current: row.environments).compactMap { entry in
            let perform = { LeoEnvironmentChange.perform(entry, row: row, actions: actions) }
            switch entry {
            case .placeholder(let title): return .label(title)
            case .toggle(let name, let isOn): return .action(title: name, checked: isOn, perform: perform)
            case .switchTo: return nil
            case .separator: return .separator
            case .editOrder(let isEnabled): return .action(title: LeoEnvironmentMenu.editOrderTitle, isEnabled: isEnabled, perform: perform)
            case .reset(let isEnabled): return .action(title: LeoEnvironmentMenu.resetTitle, isEnabled: isEnabled, perform: perform)
            }
        }
    }

    /// Switch to ▸: replaces the whole list with one environment, through
    /// the same confirm as the toggles. The agent's sole environment is
    /// checked and can't be picked again.
    private var switchNodes: [LeoMenuNode] {
        LeoEnvironmentSwitchMenu.entries(catalog: actions.environmentCatalog(for: row.host), current: row.environments).compactMap { entry in
            switch entry {
            case .placeholder(let title):
                return .label(title)
            case .switchTo(let name, let isCurrent):
                return .action(title: name, isEnabled: !isCurrent, checked: isCurrent) {
                    LeoEnvironmentChange.perform(entry, row: row, actions: actions)
                }
            case .toggle, .separator, .editOrder, .reset:
                return nil
            }
        }
    }

    private func openPluginView(_ entry: LeoPluginViewEntry) {
        guard let controller = NSApp.keyWindow?.windowController as? TerminalController else {
            actions.setRowError("No terminal window available", for: row)
            return
        }
        controller.openLeoPluginView(entry, forRow: row)
    }

    /// Leo Settings' Appearance tab on this agent's machine.
    private func editAppearanceRules() {
        showingAppearance = false
        (NSApp.delegate as? AppDelegate)?.leoRuntime.presentAppearanceRules(for: row.host)
    }

    /// Opens the workspace browser (B-005) on this agent in the window
    /// whose sidebar was clicked.
    private func browseFiles() {
        guard let controller = NSApp.keyWindow?.windowController as? TerminalController else {
            actions.setRowError("No terminal window available", for: row)
            return
        }
        controller.browseLeoFiles(forRow: row)
    }

    /// Shows this agent's browser -- on a blank page if it has none -- in
    /// the window whose sidebar was clicked.
    private func openBrowser() {
        guard let controller = NSApp.keyWindow?.windowController as? TerminalController else {
            actions.setRowError("No terminal window available", for: row)
            return
        }
        controller.openLeoAgentBrowser(forRow: row)
    }

    private func viewLogs() {
        guard let controller = NSApp.keyWindow?.windowController as? TerminalController else {
            actions.setRowError("No terminal window available", for: row)
            return
        }
        do {
            guard let runtime = (NSApp.delegate as? AppDelegate)?.leoRuntime else {
                throw LeoDaemonError.transport("Leo runtime unavailable")
            }
            let command: String
            if case .remote(let name) = row.host {
                guard let configuration = runtime.machines.configuration(for: row.host) else {
                    throw LeoDaemonError.hostUnavailable("Remote host \(name) is not configured")
                }
                command = try LeoSSHCommand(configuration: configuration).logsShellCommand(agent: row.name)
            } else {
                command = try LeoLogsCommand.build(executablePath: runtime.resolveExecutablePath(), agentName: row.name)
            }
            guard LeoCommandLauncher.openWindow(in: controller, command: command) else {
                actions.setRowError("Unable to open a terminal window", for: row)
                return
            }
        } catch {
            actions.setRowError(error.localizedDescription, for: row)
        }
    }

}

/// B-331: the chevron can't be reached inside the row's single accessibility
/// element, so a row with dispatches offers its toggle as a named action.
private struct SubagentsAccessibilityAction: ViewModifier {
    let subagents: LeoAgentRowContent.Subagents?

    @ViewBuilder func body(content: Content) -> some View {
        if let subagents {
            content.accessibilityAction(named: Text(subagents.actionName), subagents.toggle)
        } else {
            content
        }
    }
}

/// Hover can't be reached with VoiceOver: a grid member with dispatches
/// offers their popover as an action.
private struct DispatchesAccessibilityAction: ViewModifier {
    let agent: LeoAgentRow.ID
    let isOffered: Bool
    @Environment(\.leoDispatchPopover) private var popover

    @ViewBuilder func body(content: Content) -> some View {
        if isOffered, let popover {
            content.accessibilityAction(named: Text("Show Dispatches")) { popover.showForKeyboard(agent) }
        } else {
            content
        }
    }
}

/// The task indicator is hidden from VoiceOver; the row's one element says
/// its value ("Build Leo.app, 62 percent") and offers the task popover. The
/// action is offered for any task still listed, indicator or not. A grid
/// member's value already speaks the task, and replacing it would drop its
/// state, unread and dispatch counts.
private struct TaskAccessibility: ViewModifier {
    static let actionName = "Show Tasks"

    let task: LeoTaskRowSummary?
    let speaksValue: Bool
    let showTasks: () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if let task, speaksValue {
            content
                .accessibilityValue(task.spokenValue ?? "")
                .accessibilityAction(named: Text(Self.actionName), showTasks)
        } else if task != nil {
            content.accessibilityAction(named: Text(Self.actionName), showTasks)
        } else {
            content
        }
    }
}
