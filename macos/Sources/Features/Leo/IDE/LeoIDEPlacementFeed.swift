import Combine
import Foundation

/// Where the window's row sits, as it changes (step 13b): Files open on an
/// agent row puts it in the layout the store names, anything else keeps
/// today's tree (`LeoIDEPlacement.resolve`).
///
/// Every input only says something changed; the placement is read from the
/// panes and the store a turn later, once the change has landed
/// (`@Published` sends before it stores). The panes' own views hear the
/// same changes on the same turn, so a pane that opens and moves into the
/// IDE's main area never draws a frame at its dock edge first.
@MainActor enum LeoIDEPlacementFeed {
    static func placements(panes: LeoRowPanes, layout: LeoIDELayoutStore) -> AnyPublisher<LeoIDEPlacement, Never> {
        func void<P: Publisher>(_ publisher: P) -> AnyPublisher<Void, Never> where P.Failure == Never {
            publisher.map { _ in () }.eraseToAnyPublisher()
        }
        // The pane on screen's Files, whichever pane that is.
        let files = panes.$active.map { void($0.browser.objectWillChange) }.switchToLatest()
        return Publishers.Merge3(void(panes.objectWillChange), files, void(layout.changes))
            .receive(on: DispatchQueue.main)
            .prepend(())
            .map { [weak panes, weak layout] _ in
                guard let panes, let layout else { return LeoIDEPlacement.classic }
                return current(panes: panes, layout: layout)
            }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    static func current(panes: LeoRowPanes, layout: LeoIDELayoutStore) -> LeoIDEPlacement {
        var isAgentRow = false
        if case .agent = panes.activeKey { isAgentRow = true }
        return LeoIDEPlacement.resolve(filesOpen: panes.active.browser.isOpen, isAgentRow: isAgentRow, layout: layout.layout)
    }
}
