import Combine
import Foundation

/// Where the window's row sits, as it changes (step 13b): Files open on an
/// agent row puts it in the layout the store names, anything else keeps
/// today's tree (`LeoIDEPlacement.resolve`). A row the pane has no agent for
/// (the Inbox, or a row that moved to another machine) also keeps it: the
/// terminal column draws those, and the IDE layouts would leave it in a
/// collapsed drawer.
///
/// Every input only says something changed; the placement is read from the
/// panes and the store a turn later, once the change has landed
/// (`@Published` sends before it stores). The panes' own views hear the
/// same changes on the same turn, so a pane that opens and moves into the
/// IDE's main area never draws a frame at its dock edge first.
@MainActor enum LeoIDEPlacementFeed {
    static func placements(panes: LeoRowPanes, layout: LeoIDELayoutStore, agentPane: LeoAgentPaneModel) -> AnyPublisher<LeoIDEPlacement, Never> {
        func void<P: Publisher>(_ publisher: P) -> AnyPublisher<Void, Never> where P.Failure == Never {
            publisher.map { _ in () }.eraseToAnyPublisher()
        }
        // The pane on screen's Files, whichever pane that is.
        let files = panes.$active.map { void($0.browser.objectWillChange) }.switchToLatest()
        return Publishers.Merge4(void(panes.objectWillChange), files, void(layout.changes), void(agentPane.objectWillChange))
            .receive(on: DispatchQueue.main)
            .prepend(())
            .map { [weak panes, weak layout, weak agentPane] _ in
                guard let panes, let layout, let agentPane else { return LeoIDEPlacement.classic }
                return current(panes: panes, layout: layout, agentPane: agentPane)
            }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    static func current(panes: LeoRowPanes, layout: LeoIDELayoutStore, agentPane: LeoAgentPaneModel) -> LeoIDEPlacement {
        var isAgentRow = false
        if case .agent = panes.activeKey { isAgentRow = agentPane.agent != nil }
        return LeoIDEPlacement.resolve(filesOpen: panes.active.browser.isOpen, isAgentRow: isAgentRow, layout: layout.layout)
    }
}
