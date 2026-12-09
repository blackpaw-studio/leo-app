#if DEBUG
import Foundation
import LeoKit

extension LeoRuntime {
    /// Shows the spec's workspace on its row, opens the file it names, and starts taking steps.
    func startNavigationFixture(
        _ spec: LeoNavigationFixtureSpec, fixture: LeoNavigationFixture,
        in session: LeoWindowSession, controller: TerminalController
    ) async {
        let pane = await fixtureRowPane(for: spec, in: session)
        let agent = LeoEditorAgentContext(host: spec.host, name: spec.row ?? "nav-fixture", workspace: spec.workspace)
        await pane.browser.open(agent)
        fixture.registerFilesVerbs(session: session, model: model, agent: agent)
        fixture.registerQuickOpenVerbs(driver: session.quickOpen, setMachineEnabled: { [weak self] isEnabled in
            guard let self, spec.host != .local else {
                LeoNavigationFixture.logger.error("nav fixture: machine step ignored, the fixture workspace is on This Mac")
                return
            }
            do { _ = try machines.setEnabled(spec.host, isEnabled) } catch {
                LeoNavigationFixture.logger.error("nav fixture: machine step failed: \(error.localizedDescription, privacy: .public)")
            }
        })
        fixture.registerSearchVerbs(session: session)
        fixture.registerReplaceVerbs(session: session)
        fixture.registerSymbolVerbs(driver: session.quickOpen)
        if let relative = spec.open {
            let local: (@MainActor (LeoHostID) throws -> any LeoFileAccess)? = spec.host == .local ? { _ in LeoFileAccessor.local() } : nil
            let file = LeoEditorFileID(host: spec.host, path: spec.workspace + "/" + relative)
            do { try await pane.tabs.open(file, access: local) } catch {
                LeoEditorAlerts.presentError(error, on: controller.window)
            }
        }
        fixture.observeSteps()
    }

    /// The row's pane: the named agent's (shown without selecting it, as the other fixtures do:
    /// a selection would attach and resolve the production daemon), else the active one.
    private func fixtureRowPane(for spec: LeoNavigationFixtureSpec, in session: LeoWindowSession) async -> LeoRowPane {
        guard let name = spec.row else { return session.panes.active }
        let row = await LeoAgentEditFixture.waitFor(
            attempts: LeoAgentEditFixture.rowWaitAttempts, interval: LeoAgentEditFixture.rowWaitInterval,
            sleep: { try await Task.sleep(for: $0) },
            find: { [weak self] in self?.model.rows.first { $0.name == name && $0.host == spec.host } }
        )
        guard let row else {
            LeoNavigationFixture.logger.error("nav fixture: no row named \(name, privacy: .public); using the active one")
            return session.panes.active
        }
        let key = LeoRowKey.agent(host: row.host, name: row.name, dispatchID: nil)
        session.panes.activate(key)
        return session.panes.pane(for: key)
    }
}
#endif
