import AppKit
import LeoKit

/// What a Quick Open list is of: the workspace folder a row's browser shows.
struct LeoQuickOpenScope: Hashable {
    let host: LeoHostID
    let path: String
}

extension LeoWindowSession {
    /// The view Quick Open's overlay covers: the editor column while it is on screen, else the
    /// window's content (the column is collapsed while no file is open).
    var quickOpenHostView: NSView? {
        if let column = editorContainer?.view, column.window != nil, !column.isHidden,
           column.bounds.width >= LeoQuickOpenView.width / 2 {
            return column
        }
        return window?.contentView
    }

    /// A controller for the workspace the window's row browses; nil while it has none (no
    /// agent row, or an agent that reported no workspace).
    func makeQuickOpenController() -> LeoQuickOpenController? {
        let pane = panes.active
        guard let root = pane.browser.root, let path = root.path, gitWorkspace != nil else { return nil }
        let scope = LeoQuickOpenScope(host: root.host, path: path)
        let cache = quickOpenCache(for: pane, scope: scope)
        let environment = LeoQuickOpenEnvironment.make(
            pane: pane, scope: scope,
            machineName: scope.host == .local ? "This Mac" : scope.host.displayName,
            isHostOffline: { [weak self] in self?.isHostOffline(scope.host) ?? false },
            reveal: { [weak self] in _ = await self?.browserPane?.reveal(path: $0) })
        return LeoQuickOpenController(environment: environment, cache: cache)
    }

    /// The row's list for `scope`, kept while its workspace stays the same.
    private func quickOpenCache(for pane: LeoRowPane, scope: LeoQuickOpenScope) -> LeoQuickOpenFileCache {
        if let cache = pane.quickOpenCache, pane.quickOpenScope == scope { return cache }
        let cache = LeoQuickOpenFileCache(load: { [weak self, weak pane] in
            guard let self, let pane, let git = gitWorkspace?(scope.host, scope.path) else { throw CancellationError() }
            return try await pane.tabs.withFileAccess(on: scope.host) { files in
                try await LeoFileListSource.load(workspace: git, files: files)
            }
        })
        cache.observe(badges: pane.browser.$gitBadges)
        pane.quickOpenCache = cache
        pane.quickOpenScope = scope
        return cache
    }
}
