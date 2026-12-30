import AppKit
import SwiftUI
import SystemConfiguration
import LeoKit

/// A named group of rows for the sidebar's `List`, keyed by status. Rows
/// arrive already sorted (`LeoSidebarLayout`), so grouping by first
/// occurrence preserves that order without a second sort -- and a status
/// with no rows (e.g. filtered out by a search query) never produces an
/// empty section header.
struct LeoSidebarSection: Identifiable, Equatable {
    let id: String
    let title: String
    let rows: [LeoAgentRow]
    /// Header only; the rows stay listed here but aren't shown (B-010).
    let isCollapsed: Bool
    /// False for Needs You: always open, so its header has no chevron.
    let isCollapsible: Bool
    /// The header carries the row count.
    let showsCount: Bool
    /// The count reads in orange (Needs You).
    let isAlert: Bool
    /// The daemon's section this is, for a user section; nil for Needs You,
    /// Pinned and the automatic groups.
    let user: LeoAgentSection?
    /// The "N stopped" row that ends a section hiding its stopped agents; nil when it hides none.
    var stoppedRow: LeoStoppedRow?

    /// How the section draws its rows; only a user section has a style.
    var style: LeoSectionStyle { user?.style ?? .rows }

    /// Focus: the agent the card shows (the first of the section's stored
    /// order that is listed) and the rest in the section's sort order.
    private var focusSplit: (focus: String?, helpers: [String])? {
        guard style == .focus, let user else { return nil }
        return LeoSectionFocus.split(stored: user.agents, shown: rows.map(\.name))
    }

    var focusRow: LeoAgentRow? { focusSplit?.focus.flatMap { name in rows.first { $0.name == name } } }

    var helperRows: [LeoAgentRow] {
        guard let split = focusSplit else { return rows }
        return split.helpers.compactMap { name in rows.first { $0.name == name } }
    }

    /// The rows in the order the section draws them: a Focus section puts the
    /// card first, whatever its sort.
    var displayRows: [LeoAgentRow] { focusRow.map { [$0] + helperRows } ?? rows }

    /// Whether the section is one list row holding a wrapping grid (tiles,
    /// chips, focus) rather than a list row per agent.
    var isGrid: Bool { style.layoutKind == .grid }

    init(
        id: String, title: String, rows: [LeoAgentRow], isCollapsed: Bool = false,
        isCollapsible: Bool = true, showsCount: Bool = false, isAlert: Bool = false, user: LeoAgentSection? = nil,
        stoppedRow: LeoStoppedRow? = nil
    ) {
        self.user = user
        self.stoppedRow = stoppedRow
        self.id = id
        self.title = title
        self.rows = rows
        self.isCollapsed = isCollapsed
        self.isCollapsible = isCollapsible
        self.showsCount = showsCount
        self.isAlert = isAlert
    }
}

enum LeoSidebarSectioning {
    static func sections(for rows: [LeoAgentRow]) -> [LeoSidebarSection] {
        var order: [String] = []
        var rowsByKey: [String: [LeoAgentRow]] = [:]
        for row in rows {
            let key = sectionKey(for: row.status)
            if rowsByKey[key] == nil {
                order.append(key)
                rowsByKey[key] = []
            }
            rowsByKey[key]?.append(row)
        }
        return order.map { key in
            LeoSidebarSection(id: key, title: title(for: key), rows: rowsByKey[key] ?? [])
        }
    }

    static func sectionKey(for status: LeoAgentStatus) -> String {
        switch status {
        case .running: "running"
        case .starting: "starting"
        case .restoring: "restoring"
        case .stopped: "stopped"
        case .unknown(let raw): "unknown:\(raw)"
        }
    }

    static func title(for key: String) -> String {
        switch key {
        case "running": return "Running"
        case "starting": return "Starting"
        case "restoring": return LeoStatusPresentation.restoringTitle
        case "stopped": return "Stopped"
        default:
            guard key.hasPrefix("unknown:") else { return key.capitalized }
            let raw = String(key.dropFirst("unknown:".count))
            // A daemon that reports an empty status would otherwise render a
            // blank section header with rows under it.
            return raw.isEmpty ? "Unknown" : raw.capitalized
        }
    }
}

/// The machine a header's "New Agent Here…" sheet is for.
private struct LeoMachineSpawnItem: Identifiable {
    let host: LeoHostID
    var id: LeoHostID { host }
}

struct LeoSidebarView: View {
    @ObservedObject var model: LeoSidebarModel
    let windowID: LeoWindowID
    @ObservedObject var actions: LeoAgentActions
    /// This window's own plain shells (B-057): per window, while `model`'s
    /// agent list is app-wide.
    @ObservedObject var terminals: LeoWindowTerminals
    /// Unread chat messages per agent, for the row badges.
    @ObservedObject var unread: LeoChatUnreadStore
    /// The Needs-you inbox behind the pinned Inbox row; nil hides the row (tests).
    private let inbox: LeoInboxModel?
    /// Bumped by Agents ▸ Find Agent…; each change focuses the search field.
    let searchFocusRequest: Int
    /// The footer buttons' tooltips (B-065).
    @ObservedObject private var shortcutHints: LeoShortcutHints
    /// What the footer's buttons do: this window's File ▸ New Terminal and
    /// View ▸ Quick Terminal.
    private let buttonActions: LeoSidebarButtonActions
    /// When the selected terminal row's reveal is armed (B-149).
    private let revealScheduler: LeoRevealScheduler
    /// The window's toolbar height: the header clears it (the sidebar
    /// runs under the toolbar).
    @ObservedObject private var toolbarInset: LeoToolbarInset
    @State private var showingSpawn = false
    /// The machine a header's "New Agent Here…" spawns on.
    @State private var spawnMachine: LeoMachineSpawnItem?
    /// How each machine's stats are drawn (Settings ▸ Machines ▸ Stats style).
    @AppStorage(LeoStatsStyle.defaultsKey) private var statsStyleRaw = LeoStatsStyle.default.rawValue
    /// The row a "New Agent in Worktree…" sheet branches from (B-176).
    @State private var worktreeSource: LeoAgentRow?
    @State private var searchField = LeoSidebarSearchFieldHandle()
    @Environment(\.leoPluginSurfaces) var pluginSurfaces
    /// The listed plugin sections' row counts as the watcher last saw them
    /// (B-438); read so a change re-renders the list.
    @State private var pluginRowCounts: [String: Int] = [:]

    /// This window's Back / Forward; nil hides the buttons (tests). Not
    /// observed here: only the buttons redraw when it changes.
    private let history: LeoWindowHistory?

    /// This window's dispatch popover over the grid sections; nil has none.
    private let dispatchPopover: LeoDispatchPopoverController?

    /// Main-actor so a missing `shortcutHints` (tests) can be made here.
    @MainActor init(
        model: LeoSidebarModel,
        windowID: LeoWindowID,
        actions: LeoAgentActions,
        terminals: LeoWindowTerminals,
        unread: LeoChatUnreadStore? = nil,
        inbox: LeoInboxModel? = nil,
        searchFocusRequest: Int = 0,
        shortcutHints: LeoShortcutHints? = nil,
        buttonActions: LeoSidebarButtonActions = .none,
        revealScheduler: LeoRevealScheduler = .nextTurn,
        toolbarInset: LeoToolbarInset? = nil,
        dispatchPopover: LeoDispatchPopoverController? = nil,
        history: LeoWindowHistory? = nil
    ) {
        self.model = model
        self.windowID = windowID
        self.actions = actions
        self.terminals = terminals
        _unread = ObservedObject(wrappedValue: unread ?? LeoChatUnreadStore())
        self.inbox = inbox
        self.searchFocusRequest = searchFocusRequest
        _shortcutHints = ObservedObject(wrappedValue: shortcutHints ?? LeoShortcutHints())
        self.buttonActions = buttonActions
        self.revealScheduler = revealScheduler
        self.dispatchPopover = dispatchPopover
        self.history = history
        _toolbarInset = ObservedObject(wrappedValue: toolbarInset ?? LeoToolbarInset())
    }

    private var newAgentButton: some View {
        Button {
            showingSpawn = true
        } label: {
            Image(systemName: "plus")
        }
        .buttonStyle(.borderless)
        .help("New Agent…")
        .accessibilityLabel("New Agent…")
        .disabled(!model.hasConnectedMachine)
        .leoTip(.newAgent)
    }

    var body: some View {
        VStack(spacing: LeoSidebarChromeMetrics.itemSpacing) {
            LeoSidebarHeader("Agents") {
                HStack(spacing: LeoSidebarChromeMetrics.headerButtonSpacing) {
                    if let history {
                        LeoHistoryButtonsView(history: history) { direction in
                            LeoHistoryCommands.go(direction, history: history, model: model, terminals: terminals, from: windowID)
                        }
                    }
                    newAgentButton
                        .leoSidebarHeaderFrame(.newAgent)
                }
            }

            if let banner = model.appLocationBanner {
                LeoAppLocationBannerView(banner: banner) { model.moveToApplicationsRequested() }
            }

            if let banner = model.managedBanner {
                LeoManagedBannerView(banner: banner) { model.managedBannerActionRequested($0) }
            }

            LeoSidebarSearchField(
                text: $model.query,
                handle: searchField,
                onSubmit: { model.searchSubmit(from: windowID) },
                onCancel: searchEscape
            )
            .accessibilityLabel("Search agents")
            .leoSidebarHeaderFrame(.searchField)

            if let inbox {
                LeoInboxSidebarEntry(inbox: inbox, terminals: terminals) {
                    LeoSidebarSelection.select(.inbox, model: model, terminals: terminals)
                }
            }

            content
            if let panelError {
                Text(panelError).font(.caption).foregroundStyle(Color(nsColor: .systemRed))
            }
            LeoSidebarButtonBar(hints: shortcutHints, perform: buttonActions.perform)
        }
        .padding(.top, toolbarInset.headerTop)
        .padding(.horizontal, LeoSidebarChromeMetrics.horizontalInset)
        .padding(.bottom, LeoSidebarChromeMetrics.itemSpacing)
        .onChange(of: searchFocusRequest) { _ in searchField.focus() }
        #if DEBUG
        .onAppear { LeoLaunchTiming.mark("sidebarAppeared", "machines=\(model.machineHosts.count) rows=\(model.rows.count)") }
        #endif
        .sheet(isPresented: $showingSpawn) {
            SpawnAgentSheet(model: model, actions: actions) { row, disposition in
                model.requestAttach(row, from: windowID, disposition: disposition)
            }
        }
        .sheet(item: $spawnMachine) { item in
            SpawnAgentSheet(model: model, actions: actions, context: item.host) { row, disposition in
                model.requestAttach(row, from: windowID, disposition: disposition)
            }
        }
        .sheet(item: $worktreeSource) { source in
            SpawnAgentSheet(model: model, actions: actions, source: source) { row, disposition in
                model.requestAttach(row, from: windowID, disposition: disposition)
            }
        }
        .sheet(item: startPromptBinding) { item in LeoStartAgentSheet(model: model, prompt: item.prompt) }
    }

    private var panelError: String? { model.panelError }

    /// This window's "Start <name>?" prompt (B-049); the model holds one
    /// per window, so the sheet shows only where the click was.
    private var startPromptBinding: Binding<LeoStartPromptSheetItem?> {
        Binding(
            get: { model.startPrompt(in: windowID).map(LeoStartPromptSheetItem.init(prompt:)) },
            set: { newValue in
                guard newValue == nil, let prompt = model.startPrompt(in: windowID) else { return }
                model.cancelStartPrompt(prompt.id)
            }
        )
    }

    /// One section per machine, with this window's Terminals section: the
    /// shells don't need a daemon, so they show whatever state the machines
    /// are in.
    ///
    /// One list, in one place, whatever it shows (B-099, B-148): a filter
    /// that matches nothing empties it under "No matches" rather than
    /// replacing it, and the machines connecting, failing or arriving fill
    /// the list the Terminals were in. So the list's reveal of the selected
    /// terminal row (B-067) follows the list's own changes, never a new
    /// list's first appearance, which can come before AppKit has built its
    /// table.
    @ViewBuilder private var content: some View {
        sidebarList(machines: shownMachines)
            .overlay {
                if model.showsNoMatches {
                    Text("No matches").allowsHitTesting(false)
                }
            }
    }

    /// While the filter has text only machines with matches are listed.
    private var shownMachines: [LeoMachineSection] {
        LeoSidebarLayout.isFiltering(model.query) ? model.machineSections.filter { !$0.sections.isEmpty } : model.machineSections
    }

    private var statsStyle: LeoStatsStyle { LeoStatsStyle(storedValue: statsStyleRaw) }

    /// The Mac's name for the hover on This Mac's header. Read once from
    /// the system configuration store, which never waits on a name lookup
    /// the way `Host` can.
    private static let hostName = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "This Mac"

    /// Whether the window has shells: while it does, the list stays
    /// mounted, whatever the filter or the agents are doing (B-148).
    private var hasTerminals: Bool { !terminals.rows.isEmpty }

    /// The Terminals section hides when the window has no shells, and
    /// while the filter (which searches agents) has text.
    var showsTerminals: Bool { model.showsTerminals(hasTerminals: hasTerminals) }

    /// Each machine's section, this window's Terminals and the plugin
    /// sections, in the saved order (B-438). An offline machine folds to
    /// its header and a card saying why; the terminals don't depend on any
    /// daemon.
    private func sidebarList(machines: [LeoMachineSection]) -> some View {
        // Selection is required (`SelectionValue` is the optional ID
        // itself, so each row's tag is `Optional(id)`): the table then
        // never toggles the selected row off on ⌘-click, which here opens
        // a new window (B-048, D-104). `nil` still shows no selection.
        // The watcher's counts are only read so its update re-renders the
        // list; the layout reads the plugins' content as it is now.
        _ = pluginRowCounts
        let layout = blockLayout(machines: machines, pluginRows: pluginSectionRowCounts())
        let offscreen = offscreenAttention(machines: machines, layout: layout)
        // Once per update: with a dispatch open it regroups every section.
        let shown = LeoSidebarSelection.listSelection(model: model, terminals: terminals)
        return ScrollViewReader { proxy in
            List<LeoSidebarItemID?, _>(selection: selectionBinding(showing: shown)) {
                ForEach(layout.blocks) { block in
                    let mover = sectionMover(block.orderKey, in: layout)
                    switch block {
                    case .machine(let host):
                        if let machine = machines.first(where: { $0.host == host }) { machineSection(machine, mover: mover, shown: shown) }
                    case .terminals: LeoTerminalsSection(titles: terminals.titles, terminals: terminals, mover: mover)
                    case .pluginSection(let id): pluginSection(id: id, mover: mover)
                    }
                }
            }
            .listStyle(.sidebar)
            .leoHoldsScrollPosition(listing: { [model] in model.query })
            .leoDispatchPopover(dispatchPopover, model: model, terminals: terminals, windowID: windowID, shown: shown)
            .background {
                if let pluginSurfaces {
                    LeoPluginSectionRowsWatcher(surfaces: pluginSurfaces, counts: pluginSectionRowCounts) { pluginRowCounts = $0 }
                        .accessibilityHidden(true)
                }
            }
            .environment(\.sidebarRowSize, LeoDispatchRowMetrics.sidebarRowSize)
            .leoShowsOffscreenAttention(offscreen.candidates, mirroredRowCount: offscreen.rowCount, proxy: proxy)
            .leoRevealsTerminalRow(
                terminals.selection, isListed: showsTerminals, listsAgents: !model.rows.isEmpty, scheduler: revealScheduler, proxy: proxy
            )
            .leoLandsWhenTerminalsClose(
                sectionStart: layout.rowOffset(of: LeoSidebarSectionOrder.terminals),
                sectionRows: layout.rowCounts[LeoSidebarSectionOrder.terminals] ?? 0,
                isFiltering: LeoSidebarLayout.isFiltering(model.query),
                landing: LeoTerminalsSectionExit.landing(selectedAgent: model.selection, in: machines.flatMap(\.sections)),
                terminalsWillChange: terminals.objectWillChange,
                proxy: proxy
            )
            // B-171: the window's own terminal selection going (its row
            // closed) lands the list on the agent it falls back to. That
            // landing is a decision like a click: a focus report already
            // in flight doesn't reselect another agent over it. Synchronous
            // with the change, so the fence is set before such a report
            // is handled.
            .onReceive(terminals.$selection.dropFirst().filter { $0 == nil }) { _ in
                model.fenceInFlightFocusReports()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // A key equivalent, so it sees Return before the search
            // field does; there Return means the top match instead.
            // Both are a click on a row (B-049): the top match, or the
            // selection. Arrow keys only move the selection. Matched
            // by key, so ⌃C stays the terminal's (B-287).
            LeoSidebarReturnKey(isEnabled: LeoSidebarSelection.canActivate(model: model, terminals: terminals)) {
                if searchField.hasFocus {
                    model.searchSubmit(from: windowID)
                } else {
                    LeoSidebarSelection.activate(model: model, terminals: terminals, from: windowID)
                }
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .background(
            LeoSidebarArrowKeys(popover: { key in
                dispatchPopover?.handle(key, selection: LeoSidebarSelection.drawnItem(model: model, terminals: terminals)) ?? false
            }, handle: { direction in
                let outcome = LeoSidebarKeyStep.outcome(
                    from: LeoSidebarSelection.drawnItem(model: model, terminals: terminals), direction: direction,
                    items: model.navigableItems(terminalIDs: terminals.rows.map(\.id)), tileAgents: model.gridAgentIDs
                )
                switch outcome {
                case .passThrough: return false
                case .stay: return true
                case .select(let item):
                    LeoSidebarSelection.select(item, model: model, terminals: terminals)
                    return true
                }
            })
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        )
    }

    @ViewBuilder private func machineSection(
        _ machine: LeoMachineSection, mover: LeoSidebarSectionMover, shown: LeoSidebarItemID?
    ) -> some View {
        let presentation = LeoMachineHeaderPresentation(
            section: machine, style: statsStyle, hostName: Self.hostName, now: Date()
        )
        Section(header: machineHeader(machine.host, presentation, mover: mover)) {
            switch listContent(of: machine) {
            case .offline: offlineCard(machine.host, presentation)
            case .loading: machineNote("Loading agents…", showsProgress: true)
            case .noAgents: machineNote("No agents", showsProgress: false)
            case .groups: machineRows(machine, shown: shown)
            case .folded, .empty: EmptyView()
            }
        }
    }

    /// Every machine's header moves the one Agents section (B-438).
    private func machineHeader(
        _ host: LeoHostID, _ presentation: LeoMachineHeaderPresentation, mover: LeoSidebarSectionMover
    ) -> some View {
        LeoMachineSectionHeader(
            host: host, presentation: presentation, style: statsStyle, mover: mover,
            actions: LeoMachineHeaderActions(
                toggle: { model.toggleMachineCollapsed(host) },
                newAgentHere: { spawnMachine = LeoMachineSpawnItem(host: host) },
                reconnect: { model.reconnectRequested(host) },
                editMachine: { model.editMachineRequested(host) },
                disable: { model.disableMachineRequested(host) }
            )
        )
    }

    private func offlineCard(_ host: LeoHostID, _ presentation: LeoMachineHeaderPresentation) -> some View {
        LeoMachineOfflineCard(
            presentation: presentation,
            failureHint: model.connectionFailureHint(host),
            reconnect: { model.reconnectRequested(host) },
            openSSH: { model.sshRequested($0) },
            startDaemon: host == .local ? (model.daemonStartAction.title, { model.startDaemonTapped() }) : nil
        )
        .listRowInsets(LeoDispatchRowMetrics.agentRowInsets)
    }

    /// A machine's own sections (Needs You, Pinned, then the groups), each
    /// under a small title row.
    @ViewBuilder private func machineRows(_ machine: LeoMachineSection, shown: LeoSidebarItemID?) -> some View {
        if showsAssistantSuggestion(machine.host), let names = model.assistantSuggestion(for: machine.host) {
            assistantSuggestionRow(count: names.count, host: machine.host)
        }
        ForEach(machine.sections) { section in
            subsectionHeader(section, host: machine.host)
            agentRows(section, host: machine.host, shown: shown)
        }
    }

    private func machineNote(_ text: String, showsProgress: Bool) -> some View {
        HStack(spacing: 6) {
            if showsProgress { ProgressView().controlSize(.small) }
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
        .listRowInsets(LeoDispatchRowMetrics.agentRowInsets)
    }

    /// A machine's status group (Needs You, Running…) as a title row: a
    /// `List` section can't nest, so the machine owns the real `Section`.
    @ViewBuilder private func subsectionHeader(_ section: LeoSidebarSection, host: LeoHostID) -> some View {
        Group {
            if LeoSidebarLayout.isFiltering(model.query) {
                Text(section.title)
            } else {
                LeoSidebarSectionHeader(
                    section: section, toggle: { model.toggleCollapsed(section.id, host: host) },
                    dragSource: section.user.map { user in
                        LeoSidebarDragSource(controller: model.dragController, item: .item(.section(host: host, id: user.id)))
                    }
                )
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .listRowInsets(LeoDispatchRowMetrics.agentRowInsets)
        .modifier(LeoSectionHeaderModifier(model: model, section: section, host: host))
    }

    /// Plugin section entries, hidden while the filter (which searches
    /// agents) has text.
    var shownPluginEntries: [LeoPluginSidebarSectionEntry] {
        guard let sections = model.pluginSections, !LeoSidebarLayout.isFiltering(model.query) else { return [] }
        return sections.entries
    }

    @ViewBuilder private func pluginSection(id: String, mover: LeoSidebarSectionMover) -> some View {
        if let sections = model.pluginSections, let entry = shownPluginEntries.first(where: { $0.id == id }) {
            LeoPluginSidebarSection(sections: sections, slots: sections.host.slots, entry: entry, mover: mover)
        }
    }

    /// The window's selection: its terminal row, else the app-wide agent.
    private func selectionBinding(showing shown: LeoSidebarItemID?) -> Binding<LeoSidebarItemID?> {
        Binding(
            get: { shown },
            set: { LeoSidebarSelection.applyListWrite($0, model: model, terminals: terminals) }
        )
    }

    @ViewBuilder private func agentRows(_ section: LeoSidebarSection, host: LeoHostID, shown: LeoSidebarItemID?) -> some View {
        switch section.style.layoutKind {
        case .grid: gridRows(section, host: host, shown: shown)
        case .list: memberRows(section, host: host, shown: shown)
        }
        stoppedRow(section, host: host)
    }

    /// The "N stopped" row under an open section that hides stopped agents.
    /// Untagged, so the arrow keys and the list's selection skip it.
    @ViewBuilder private func stoppedRow(_ section: LeoSidebarSection, host: LeoHostID) -> some View {
        if let row = section.stoppedRow, !section.isCollapsed {
            LeoStoppedRowView(row: row) { model.toggleStoppedRevealed(LeoSectionKey(host: host, sectionID: section.id)) }
                .listRowInsets(LeoDispatchRowMetrics.agentRowInsets)
                .leoSelectionDisabled()
        }
    }

    private func memberRows(_ section: LeoSidebarSection, host: LeoHostID, shown: LeoSidebarItemID?) -> some View {
        ForEach(Array((section.isCollapsed ? [] : section.rows).enumerated()), id: \.element.id) { index, row in
            agentRowView(row, section: section, presentation: section.style == .compact ? .compact : .row, shown: shown)
                .listRowInsets(LeoDispatchRowMetrics.agentRowInsets)
                .tag(Optional(LeoSidebarItemID.agent(row.id)))
                .id(LeoSidebarItemID.agent(row.id))
                .modifier(LeoSectionMemberModifier(model: model, section: section, row: row, index: index))
            // Its live dispatches (B-257), right under it; they follow the
            // row's filter and collapse. Untagged (never selected) unless
            // the daemon can attach to one (B-266).
            let dispatches = model.visibleDispatchRows(for: row)
            ForEach(dispatches) { item in
                dispatchRow(item, under: row, endsGroup: item.id == dispatches.last?.id)
                    .listRowInsets(LeoDispatchRowMetrics.listRowInsets)
            }
        }
    }

    /// A tiles, chips or focus section is one list row holding a wrapping grid
    /// (see `LeoSidebarListRows`); the row itself is never selected, each tile
    /// selects its agent through the row's click.
    @ViewBuilder private func gridRows(_ section: LeoSidebarSection, host: LeoHostID, shown: LeoSidebarItemID?) -> some View {
        if !section.isCollapsed, !section.rows.isEmpty {
            gridContent(section, shown: shown)
                .padding(.vertical, section.style == .chips ? LeoAgentChipMetrics.verticalInset : LeoAgentTileMetrics.verticalInset)
                .listRowInsets(LeoDispatchRowMetrics.agentRowInsets)
                .leoSelectionDisabled()
                // The row `scrollTo` can reach; a tile inside it can't be.
                .id(LeoTilesRowID(host: host, sectionID: section.id))
        }
    }

    @ViewBuilder private func gridContent(_ section: LeoSidebarSection, shown: LeoSidebarItemID?) -> some View {
        switch section.style {
        case .chips:
            LeoChipFlowLayout {
                ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                    gridMember(row, section: section, index: index, presentation: .chip, shown: shown)
                }
            }
        case .focus:
            VStack(alignment: .leading, spacing: LeoFocusCardMetrics.gap) {
                if let focus = section.focusRow {
                    gridMember(focus, section: section, index: 0, presentation: .card, shown: shown)
                }
                if !section.helperRows.isEmpty {
                    LeoTileFlowLayout(tileSize: LeoAgentTileMetrics.helperSize, spacing: LeoAgentTileMetrics.helperSpacing) {
                        ForEach(Array(section.helperRows.enumerated()), id: \.element.id) { index, row in
                            gridMember(
                                row, section: section, index: index + (section.focusRow == nil ? 0 : 1), presentation: .helperTile,
                                shown: shown)
                        }
                    }
                }
            }
        default:
            LeoTileFlowLayout {
                ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                    gridMember(row, section: section, index: index, presentation: .tile, shown: shown)
                }
            }
        }
    }

    private func gridMember(
        _ row: LeoAgentRow, section: LeoSidebarSection, index: Int, presentation: LeoAgentRowView.Presentation,
        shown: LeoSidebarItemID?
    ) -> some View {
        agentRowView(row, section: section, presentation: presentation, shown: shown)
            .id(LeoSidebarItemID.agent(row.id))
            .leoDispatchAnchor(dispatchPopover, agent: row.id)
            .modifier(LeoSectionMemberModifier(model: model, section: section, row: row, index: index, isFocusCard: presentation == .card))
    }

    private func agentRowView(
        _ row: LeoAgentRow, section: LeoSidebarSection, presentation: LeoAgentRowView.Presentation, shown: LeoSidebarItemID?
    ) -> some View {
        let isGrid = presentation != .row && presentation != .compact
        return LeoAgentRowView(
            row: row,
            isSelected: shown == .agent(row.id),
            attach: { row, disposition in model.requestAttach(row, from: windowID, disposition: disposition) },
            click: { model.rowClicked(row, modifierFlags: $0, clickCount: $1, from: windowID) },
            actions: actions,
            error: model.rowErrors[row.id],
            errorCode: model.rowErrorCodes[row.id],
            nameHighlights: model.searchHighlights(for: row),
            isPinned: model.isPinned(row.id),
            togglePin: { model.togglePin(row.id) },
            sectionLayout: model.layouts[row.host],
            sectionActions: model.sectionMenuActions(for: row),
            newWorktreeAgent: { worktreeSource = row },
            environmentsSupported: model.features(for: row.host).contains(.agentEnvironments),
            appearanceSupported: model.features(for: row.host).contains(.agentAppearance),
            movesSupported: model.features(for: row.host).contains(.agentMove),
            inWorkingSection: section.id == LeoSidebarLayout.workingSectionID,
            unreadCount: unread.count(for: row.id),
            subagents: isGrid ? nil : subagents(for: row),
            dispatchCount: isGrid ? model.dispatchCount(for: row) : nil,
            presentation: presentation,
            dragSource: dragSource(for: row, isTile: isGrid)
        )
    }

    /// An agent drags to a section whenever its host has sections and the
    /// filter is off. Its row then owns its presses, so a click also makes the
    /// selection the list would have made; a tile has no list selection.
    private func dragSource(for row: LeoAgentRow, isTile: Bool) -> LeoSidebarDragSource? {
        guard model.layouts[row.host] != nil, !LeoSidebarLayout.isFiltering(model.query) else { return nil }
        let select = { LeoSidebarSelection.applyListWrite(.agent(row.id), model: model, terminals: terminals) }
        return LeoSidebarDragSource(
            controller: model.dragController, item: .item(.agent(row.id)),
            selectInList: isTile ? nil : select
        )
    }

    /// The chevron for a row with dispatches (B-331); only once the daemon's
    /// dispatch tree is shown (the children are empty otherwise).
    private func subagents(for row: LeoAgentRow) -> LeoAgentRowContent.Subagents? {
        guard model.hasSubagents(row) else { return nil }
        return LeoAgentRowContent.Subagents(
            isCollapsed: model.areSubagentsCollapsed(row),
            runningCount: model.runningSubagentCount(for: row),
            toggle: { model.toggleSubagentsCollapsed(row) }
        )
    }

    /// Only a selectable row is tagged, so only it takes the list's selection.
    @ViewBuilder private func dispatchRow(_ item: LeoDispatchRowItem, under row: LeoAgentRow, endsGroup: Bool) -> some View {
        let ref = LeoDispatchRef(host: row.host, id: item.id)
        let content = LeoDispatchItemRow(
            item: item, row: row, model: model, windowID: windowID,
            isHighlighted: LeoSidebarSelection.current(model: model, terminals: terminals) == .dispatch(ref), endsGroup: endsGroup
        )
        if model.isDispatchSelectable(item.node.dispatch, host: row.host) {
            content.tag(Optional(LeoSidebarItemID.dispatch(ref))).id(LeoSidebarItemID.dispatch(ref))
        } else {
            content
        }
    }

    private func searchEscape() {
        switch model.searchEscape() {
        case .cleared: break
        case .leaveField: searchField.focusTerminal()
        }
    }
}

/// Shown while Leo runs outside /Applications and managed features are off.
struct LeoAppLocationBannerView: View {
    let banner: LeoAppLocationBanner
    let move: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "folder.badge.questionmark")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(banner.title).font(.callout.weight(.semibold))
                Text(banner.detail).font(.caption).foregroundStyle(.secondary)
                Button(banner.actionTitle, action: move).controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(banner.title)
    }
}

/// B5: the local managed daemon's state, with its actions (takeover offer,
/// Login Items approval, move back, retry).
struct LeoManagedBannerView: View {
    let banner: LeoManagedBanner
    let perform: (LeoManagedBannerAction) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "gearshape.2")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(banner.title).font(.callout.weight(.semibold))
                Text(banner.detail).font(.caption).foregroundStyle(.secondary)
                if banner.actions.isEmpty {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 6) {
                        ForEach(banner.actions, id: \.title) { action in
                            Button(action.title) { perform(action) }.controlSize(.small)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(banner.title)
    }
}

/// "Disconnected from <host>" with the sanitized reason and Retry (D-061).
/// Calm: one static banner, no motion beyond the system's small spinner
/// while a Retry is in flight.
struct LeoDisconnectedBannerView: View {
    let banner: LeoDisconnectedBanner
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "bolt.horizontal.circle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(banner.title).font(.callout.weight(.semibold))
                Text(banner.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(banner.reasonLineLimit)
                    .truncationMode(.tail)
                    .help(banner.reasonHelp)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if banner.isRetrying {
                ProgressView().controlSize(.small).accessibilityLabel("Reconnecting")
            }
            Button("Retry", action: retry).controlSize(.small)
        }
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(banner.title)
    }
}
