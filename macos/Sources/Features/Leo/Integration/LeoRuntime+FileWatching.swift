import AppKit
import Combine
import Foundation
import LeoKit

/// Stats files of a row's remote hosts through one `LeoFileAccess` per host, shared by every document
/// the row's watcher polls. An access that fails is dropped and made again on the next stat, since a
/// tunnel that dropped and came back leaves the old one dead.
@MainActor final class LeoWatchStatter {
    private let makeAccess: @MainActor (LeoHostID) throws -> any LeoFileAccess
    private var accesses: [LeoHostID: any LeoFileAccess] = [:]

    init(makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess) {
        self.makeAccess = makeAccess
    }

    deinit {
        let open = Array(accesses.values)
        Task { for access in open { await access.close() } }
    }

    func stat(_ id: LeoEditorFileID) async -> LeoWatchStat {
        let access: any LeoFileAccess
        do {
            access = try existingAccess(for: id.host)
        } catch {
            return .failed
        }
        do {
            return .version(try await access.stat(id.path).version)
        } catch LeoFileAccessError.notFound {
            return .absent
        } catch {
            if let dead = accesses.removeValue(forKey: id.host) { Task { await dead.close() } }
            return .failed
        }
    }

    private func existingAccess(for host: LeoHostID) throws -> any LeoFileAccess {
        if let access = accesses[host] { return access }
        let made = try makeAccess(host)
        accesses[host] = made
        return made
    }
}

extension LeoRuntime {
    /// The watch on a row's open files. Every row has one: an agent row follows its agent's activity,
    /// any other only the files themselves. `window` is the window showing the row, for which files
    /// count as visible.
    func makeFileWatcher(for key: LeoRowKey, pane: LeoRowPane, window: @escaping @MainActor () -> NSWindow?) -> LeoOpenFileWatcher {
        let statter = LeoWatchStatter(makeAccess: { [weak self] host in
            guard let machines = self?.machines else { throw LeoFileAccessError.unavailable(reason: "Leo is shutting down.") }
            return try machines.makeFileAccess(for: host)
        })
        var dependencies = LeoOpenFileWatcherDependencies(
            sleep: { try await Task.sleep(for: $0) },
            makeEventSource: { id in id.host == .local ? LeoDispatchFileEventSource(path: id.path) : nil },
            stat: { await statter.stat($0) })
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
    /// occlusion or minimizing, a tab being selected, and the row coming on or off screen. The pane's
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
            pane.tabs.$selected.map { _ in }.eraseToAnyPublisher(),
            pane.objectWillChange.map { _ in }.eraseToAnyPublisher(),
            pane.onScreenChanges.eraseToAnyPublisher(),
        ]
        return Publishers.MergeMany(windows + paneChanges).receive(on: DispatchQueue.main).eraseToAnyPublisher()
    }
}
