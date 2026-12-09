#if DEBUG
import Foundation
import LeoKit

extension LeoNavigationFixture {
    /// `files:open`, `files:close`, `files:select` (a click on the fixture row), `files:openfile:<relative path>` (a click on a row in Files) and
    /// `files:changes` (the Changes toolbar button), `files:sidebar:show|hide`: Browse Files on the pane on screen, opened and closed as the
    /// toolbar's Files toggle does (`browser.open` / `browser.close`), so a capture can compare the
    /// window before and after with nothing clicked.
    func registerFilesVerbs(session: LeoWindowSession, model: LeoSidebarModel, agent: LeoEditorAgentContext) {
        register("files") { argument in
            if let relative = argument?.dropFirst("openfile:".count), argument?.hasPrefix("openfile:") == true {
                // The navigator's own path: a double-click on the row.
                await session.browser.openFile((agent.workspace ?? "") + "/" + relative)
                return true
            }
            switch argument {
            case "open": await session.browser.open(agent)
            case "close": await session.browser.close()
            case "select":
                // A click on the agent's sidebar row: attaches its terminal and chat.
                guard let row = model.rows.first(where: { $0.name == agent.name && $0.host == agent.host }) else { return false }
                LeoSidebarSelection.select(.agent(row.id), model: model, terminals: session.terminals)
            case "changes": session.panes.active.showChanges()
            case "sidebar:show": session.setSidebarVisible(true)
            case "sidebar:hide": session.setSidebarVisible(false)
            default: return false
            }
            return true
        }
    }
}
#endif
