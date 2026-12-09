#if DEBUG
import Foundation
import LeoKit

extension LeoNavigationFixture {
    /// `files:open`, `files:close` and `files:changes` (the Changes toolbar button): Browse Files on the pane on screen, opened and closed as the
    /// toolbar's Files toggle does (`browser.open` / `browser.close`), so a capture can compare the
    /// window before and after with nothing clicked.
    func registerFilesVerbs(session: LeoWindowSession, agent: LeoEditorAgentContext) {
        register("files") { argument in
            switch argument {
            case "open": await session.browser.open(agent)
            case "close": await session.browser.close()
            case "changes": session.panes.active.showChanges()
            default: return false
            }
            return true
        }
    }
}
#endif
