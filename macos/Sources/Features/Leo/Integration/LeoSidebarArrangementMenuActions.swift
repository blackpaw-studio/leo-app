import AppKit
import LeoKit

/// Agents ▸ Pin Agent (⌥⌘P), Agents ▸ Sort By (B-010), Agents ▸ Group By and
/// View ▸ Hide Subagents (⌥⌘S, B-331). The pin acts on
/// the sidebar's selection, like the other agent commands; the row's
/// context menu offers the same toggle.
extension TerminalController {
    @IBAction func toggleSelectedLeoAgentPin(_ sender: Any?) {
        guard leoSession != nil, let runtime = leoRuntime, let row = selectedLeoRow else { return }
        runtime.model.togglePin(row.id)
    }

    /// Move to Section ▸ is a submenu; the item itself does nothing.
    @IBAction func moveSelectedLeoAgentToSection(_ sender: Any?) {}

    /// Agents ▸ Make Focus Agent: the selected agent becomes its Focus section's card.
    @IBAction func makeSelectedLeoAgentFocus(_ sender: Any?) {
        guard let runtime = leoRuntime, let row = selectedLeoRow else { return }
        runtime.model.sectionMenuActions(for: row).makeFocus()
    }

    @IBAction func sortLeoAgentsByLastActivity(_ sender: Any?) { leoRuntime?.model.setSortOrder(.lastActivity) }

    @IBAction func sortLeoAgentsByName(_ sender: Any?) { leoRuntime?.model.setSortOrder(.name) }

    @IBAction func groupLeoAgentsByStatus(_ sender: Any?) { leoRuntime?.model.setGroupBy(.status) }

    @IBAction func groupLeoAgentsByAttention(_ sender: Any?) { leoRuntime?.model.setGroupBy(.attention) }

    @IBAction func toggleLeoHideSubagents(_ sender: Any?) { leoRuntime?.model.toggleHideSubagents() }

    /// View ▸ Show/Hide Agent Pane: opens or closes the drawer on the selected tab.
    @IBAction func toggleLeoAgentPane(_ sender: Any?) { leoSession?.agentPane?.toggle() }

    func validateLeoAgentPaneMenuItem(_ item: NSMenuItem) -> Bool {
        item.title = leoToolState.agentPaneMenuTitle
        return leoToolState.agentPane.isEnabled
    }

    /// Pin Agent (⌥⌘P) stays one fixed item: hidden and disabled on a host with
    /// sections, where Move to Section ▸ replaces it.
    func validateLeoPinMenuItem(_ item: NSMenuItem) -> Bool {
        let model = leoRuntime?.model
        let state = LeoMenuCommands.pinItemState(
            hostHasSections: selectedLeoRow.map { model?.sectionLayout(for: $0.host) != nil } ?? false,
            canTogglePin: LeoMenuCommands.canTogglePin(selectedLeoAgentContext)
        )
        let isPinned = selectedLeoRow.map { model?.isPinned($0.id) ?? false } ?? false
        item.title = LeoMenuCommands.pinToggleTitle(isPinned: isPinned)
        item.isHidden = state.isHidden
        return state.isEnabled
    }

    /// Move to Section ▸, on a host with sections: its submenu is built here
    /// from the selected agent and the host's layout.
    func validateLeoMoveToSectionMenuItem(_ item: NSMenuItem) -> Bool {
        let model = leoRuntime?.model
        let row = selectedLeoRow
        let layout = row.flatMap { model?.sectionLayout(for: $0.host) }
        let state = LeoMenuCommands.moveToSectionItemState(
            hostHasSections: layout != nil, canMove: LeoMenuCommands.canTogglePin(selectedLeoAgentContext)
        )
        item.isHidden = state.isHidden
        item.submenu = layout.flatMap { layout in
            row.flatMap { row in
                model.map {
                    LeoSectionNSMenu.make(
                        items: LeoSectionMenu.items(layout: layout, agent: row.name, isPinned: false), actions: $0.sectionMenuActions(for: row)
                    )
                }
            }
        }
        return state.isEnabled
    }

    func validateLeoMakeFocusMenuItem(_ item: NSMenuItem) -> Bool {
        let layout = selectedLeoRow.flatMap { leoRuntime?.model.sectionLayout(for: $0.host) }
        let canMakeFocus = selectedLeoRow.map { LeoSectionMenu.canMakeFocus(layout: layout, agent: $0.name) } ?? false
        let state = LeoMenuCommands.makeFocusItemState(canMakeFocus: canMakeFocus)
        item.isHidden = state.isHidden
        return state.isEnabled
    }

    func validateLeoSortMenuItem(_ item: NSMenuItem, order: LeoSidebarSortOrder) -> Bool {
        item.state = leoRuntime?.model.preferences.sortOrder == order ? .on : .off
        return leoSession != nil
    }

    func validateLeoGroupMenuItem(_ item: NSMenuItem, groupBy: LeoSidebarGroupBy) -> Bool {
        item.state = leoRuntime?.model.preferences.groupBy == groupBy ? .on : .off
        return leoSession != nil
    }

    func validateLeoHideSubagentsMenuItem(_ item: NSMenuItem) -> Bool {
        item.title = LeoMenuCommands.hideSubagentsTitle(isHidden: leoRuntime?.model.hidesSubagents ?? false)
        return leoSession != nil
    }
}

/// The Agents menu's section submenu, built fresh on each validation.
@MainActor enum LeoSectionNSMenu {
    private final class ActionItem: NSMenuItem {
        private let handler: () -> Void

        init(title: String, handler: @escaping () -> Void) {
            self.handler = handler
            super.init(title: title, action: #selector(fire), keyEquivalent: "")
            target = self
        }

        required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

        @objc private func fire() { handler() }
    }

    static func make(items: [LeoSectionMenu.Item], actions: LeoSectionMenuActions) -> NSMenu {
        let menu = NSMenu(title: LeoMenuCommands.moveToSectionTitle)
        menu.autoenablesItems = false
        for item in items {
            switch item {
            case .section(let id, let name, let isCurrent):
                let entry = ActionItem(title: name) { actions.move(id) }
                entry.state = isCurrent ? .on : .off
                entry.isEnabled = item.isEnabled
                menu.addItem(entry)
            case .newSection:
                menu.addItem(.separator())
                menu.addItem(ActionItem(title: "New Section…", handler: actions.create))
            case .removeFromSection:
                menu.addItem(ActionItem(title: "Remove from Section", handler: actions.remove))
            case .pin, .makeFocus:
                break
            }
        }
        return menu
    }
}
