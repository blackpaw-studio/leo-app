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

    /// Pin Agent on a host with no sections; "Move to Section ▸" (no ⌥⌘P) on
    /// one that has them.
    func validateLeoPinMenuItem(_ item: NSMenuItem) -> Bool {
        let model = leoRuntime?.model
        if let model, let row = selectedLeoRow, let layout = model.sectionLayout(for: row.host) {
            item.title = LeoMenuCommands.moveToSectionTitle
            item.keyEquivalent = ""
            item.submenu = LeoSectionNSMenu.make(
                items: LeoSectionMenu.items(layout: layout, agent: row.name, isPinned: false), actions: model.sectionMenuActions(for: row)
            )
        } else {
            let isPinned = selectedLeoRow.map { model?.isPinned($0.id) ?? false } ?? false
            item.title = LeoMenuCommands.pinToggleTitle(isPinned: isPinned)
            item.keyEquivalent = "p"
            item.keyEquivalentModifierMask = [.option, .command]
            item.submenu = nil
        }
        return LeoMenuCommands.canTogglePin(selectedLeoAgentContext)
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
                menu.addItem(entry)
            case .newSection:
                menu.addItem(.separator())
                menu.addItem(ActionItem(title: "New Section…", handler: actions.create))
            case .removeFromSection:
                menu.addItem(ActionItem(title: "Remove from Section", handler: actions.remove))
            case .pin:
                break
            }
        }
        return menu
    }
}
