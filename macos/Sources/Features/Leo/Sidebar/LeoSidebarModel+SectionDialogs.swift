import AppKit
import LeoKit

/// The section edits that ask the user first. Each is one operation on the
/// host's layout once the dialog says yes.
extension LeoSidebarModel {
    /// "New Section…" from an agent's menu: names a section and puts the agent in it.
    func promptNewSection(movingAgent name: String, host: LeoHostID, in window: NSWindow? = NSApp.keyWindow) {
        Task {
            guard let section = await LeoSectionDialogs.promptName(
                title: "New Section", message: "Name the section for \(name).", confirm: "Create", initial: "", in: window
            ) else { return }
            await applySectionOperation(
                .create(id: UUID().uuidString, name: section, density: .rows, agents: [name], index: nil), host: host
            )
        }
    }

    func promptRenameSection(_ sectionID: String, host: LeoHostID, in window: NSWindow? = NSApp.keyWindow) {
        guard let section = layouts[host]?.sections.first(where: { $0.id == sectionID }) else { return }
        Task {
            guard let name = await LeoSectionDialogs.promptName(
                title: "Rename Section", message: "Choose a new name.", confirm: "Rename", initial: section.name, in: window
            ) else { return }
            await applySectionOperation(.rename(id: sectionID, name: name), host: host)
        }
    }

    /// Asks first when the section holds agents.
    func requestDeleteSection(_ sectionID: String, host: LeoHostID, in window: NSWindow? = NSApp.keyWindow) {
        guard let section = layouts[host]?.sections.first(where: { $0.id == sectionID }) else { return }
        guard deletionNeedsConfirmation(of: sectionID, host: host) else {
            performSectionOperation(.delete(id: sectionID), host: host)
            return
        }
        Task {
            guard await LeoSectionDialogs.confirmDelete(section: section.name, agentCount: section.agents.count, in: window) else { return }
            await applySectionOperation(.delete(id: sectionID), host: host)
        }
    }
}

extension LeoSidebarModel {
    /// What the Move to Section items do for `row`: the row's context menu and
    /// the Agents menu share them. Choosing the agent's own section does nothing.
    func sectionMenuActions(for row: LeoAgentRow) -> LeoSectionMenuActions {
        LeoSectionMenuActions(
            move: { [weak self] id in
                guard let self, layouts[row.host]?.section(containing: row.name)?.id != id else { return }
                performSectionOperation(.moveAgent(row.name, toSection: id, index: nil), host: row.host)
            },
            create: { [weak self] in self?.promptNewSection(movingAgent: row.name, host: row.host) },
            remove: { [weak self] in self?.performSectionOperation(.removeAgent(row.name), host: row.host) },
            makeFocus: { [weak self] in
                guard let section = self?.layouts[row.host]?.section(containing: row.name) else { return }
                self?.performSectionOperation(.makeFocus(id: section.id, agent: row.name), host: row.host)
            },
            togglePin: { [weak self] in self?.togglePin(row.id) }
        )
    }
}
