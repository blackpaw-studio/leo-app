#if DEBUG
import Foundation
import LeoKit

extension LeoRuntime {
    /// Shows the spec's row, registers the verbs, opens the file, and starts taking steps.
    func startEditorFixture(
        _ spec: LeoEditorFixtureSpec, fixture: LeoEditorFixture,
        in session: LeoWindowSession, controller: TerminalController
    ) async {
        if let name = spec.row { await showFixtureRow(named: name, on: spec.host, in: session) }
        let local: (@MainActor (LeoHostID) throws -> any LeoFileAccess)? = spec.host == .local ? { _ in LeoFileAccessor.local() } : nil
        let openFile: @MainActor () async -> Bool = {
            do {
                try await session.editor.open(LeoEditorFileID(host: spec.host, path: spec.path), access: local)
                return true
            } catch {
                LeoEditorAlerts.presentError(error, on: controller.window)
                return false
            }
        }
        fixture.registerBaseVerbs(open: openFile)
        fixture.registerFoldVerbs()
        fixture.registerCaretVerbs()
        _ = await openFile()
        fixture.observeSteps()
    }

    /// Shows `name`'s row without selecting it: a selection would attach and resolve the production daemon.
    private func showFixtureRow(named name: String, on host: LeoHostID, in session: LeoWindowSession) async {
        let row = await LeoAgentEditFixture.waitFor(
            attempts: LeoAgentEditFixture.rowWaitAttempts, interval: LeoAgentEditFixture.rowWaitInterval,
            sleep: { try await Task.sleep(for: $0) },
            find: { [weak self] in self?.model.rows.first { $0.name == name && $0.host == host } }
        )
        guard let row else {
            LeoEditorFixture.logger.error("editor fixture: no row named \(name, privacy: .public); using the active one")
            return
        }
        let key = LeoRowKey.agent(host: row.host, name: row.name, dispatchID: nil)
        session.panes.activate(key)
        await session.panes.pane(for: key).browser.open(LeoEditorAgentContext(host: row.host, name: row.name, workspace: row.workspace))
    }
}
#endif
