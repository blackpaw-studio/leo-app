import AppKit
import Combine
import Foundation
import LeoKit

extension LeoRuntime {
    /// The watch on a row's open files. Every row has one: an agent row follows its agent's activity,
    /// any other only the files themselves. `window` is the window showing the row, for which files
    /// count as visible.
    func makeFileWatcher(for key: LeoRowKey, pane: LeoRowPane, window: @escaping @MainActor () -> NSWindow?) -> LeoOpenFileWatcher {
        var dependencies = LeoOpenFileWatcherDependencies(
            sleep: { try await Task.sleep(for: $0) },
            makeEventSource: { id in id.host == .local ? LeoDispatchFileEventSource(path: id.path) : nil })
        dependencies.isVisibleInKeyOrMain = { [weak pane] id in
            guard let pane, pane.isOnScreen, let window = window(), window.isKeyWindow || window.isMainWindow,
                window.occlusionState.contains(.visible), !window.isMiniaturized
            else { return false }
            return pane.groups.contains { $0.selected?.document?.fileID == id }
        }
        dependencies.visibilityChanges = Self.visibilityChanges(of: pane)
        if case .agent(let host, let name, let dispatchID) = key {
            dependencies.reachability = Self.reachabilityFeed(machines.connectionStates, host: host)
            dependencies.agentWorking = Self.agentWorkingFeed(model.$snapshots.eraseToAnyPublisher(), host: host, name: name)
            dependencies.activityLines = model.activityLines(for: LeoAgentIdentity(host: host, name: name, dispatchID: dispatchID))
        }
        return LeoOpenFileWatcher(store: pane.tabs.store, dependencies: dependencies)
    }

    /// Anything that can change whether a window that is key or main shows a file: the window's focus,
    /// occlusion or minimizing, a tab being selected or retargeted in either group, and the row coming on or off screen. The pane's
    /// own changes publish before they land, so those are read a turn later.
    static func visibilityChanges(of pane: LeoRowPane) -> AnyPublisher<Void, Never> {
        let center = NotificationCenter.default
        let windows: [AnyPublisher<Void, Never>] = [
            NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
            NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification,
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
        ].map { center.publisher(for: $0).map { _ in }.eraseToAnyPublisher() }
        let paneChanges: [AnyPublisher<Void, Never>] = [
            shownTabChanges(in: pane.tabs),
            pane.$secondary.map { group in group.map(shownTabChanges(in:)) ?? Empty().eraseToAnyPublisher() }.switchToLatest().eraseToAnyPublisher(),
            pane.objectWillChange.map { _ in }.eraseToAnyPublisher(),
            pane.onScreenChanges.eraseToAnyPublisher(),
        ]
        return Publishers.MergeMany(windows + paneChanges).receive(on: DispatchQueue.main).eraseToAnyPublisher()
    }

    /// A group's selected tab changing, and that tab's document landing or being replaced (the store
    /// announces a document before its tab holds it, so the tab's own change is what settles it).
    private static func shownTabChanges(in group: LeoEditorTabs) -> AnyPublisher<Void, Never> {
        group.$selected
            .map { tab in tab.map { $0.$document.map { _ in }.eraseToAnyPublisher() } ?? Just(()).eraseToAnyPublisher() }
            .switchToLatest()
            .eraseToAnyPublisher()
    }
}
