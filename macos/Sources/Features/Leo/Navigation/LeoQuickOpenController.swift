import Combine
import Foundation
import LeoKit

/// What Quick Open needs from its window, so the controller runs against fakes.
struct LeoQuickOpenEnvironment {
    var host: LeoHostID
    /// The workspace folder: the list's paths are relative to it.
    var root: String
    var workspaceName: String
    var machineName: String
    /// Most recent first, the open files included.
    var recents: @MainActor () -> [LeoEditorFileID]
    var openFiles: @MainActor () -> Set<LeoEditorFileID>
    /// The file the editor shows, for a bare `:line`.
    var currentFile: @MainActor () -> LeoEditorFileID?
    /// The row's git badges, by absolute path.
    var badges: @MainActor () -> [String: LeoGitBadge]
    var isHostOffline: @MainActor () -> Bool
    var open: @MainActor (_ file: LeoEditorFileID, _ line: Int?, _ toSide: Bool) async throws -> Void
    var reveal: @MainActor (_ absolutePath: String) async -> Void
    /// The current file's symbols, for `@` (Go to Symbol).
    var symbols = LeoSymbolEnvironment.none
}

/// Quick Open's model (spec 03a): ranks the cached file list for each query, and runs the
/// panel's actions. Pure of AppKit; the view binds to it.
@MainActor final class LeoQuickOpenController: ObservableObject {
    struct Row: Identifiable, Equatable {
        /// Relative to the workspace folder.
        let path: String
        let name: String
        let folder: String
        /// UTF-16 offsets into `name` and `folder` of the characters the query matched.
        let nameIndices: [Int]
        let folderIndices: [Int]
        let isModified: Bool
        let isRecent: Bool
        var id: String { path }
    }

    /// ↩, ⌥↩ and ⌘↩.
    enum Target { case editor, side, reveal }

    typealias Ranker = @Sendable (_ query: String, _ paths: [String], _ recents: [String], _ limit: Int) async
        -> [LeoPathFuzzyMatcher.Ranked]

    static let rowLimit = 100
    static let deletedNotice = "This file no longer exists"

    /// "Showing the first N files" when the list stopped at a cap, with the real count.
    var truncationNote: String? {
        isTruncated ? "Showing the first \((list?.paths.count ?? 0).formatted()) files" : nil
    }

    @Published private(set) var rows: [Row] = []
    @Published var selectedIndex = 0
    @Published private(set) var query = ""
    /// Why the last action did nothing; cleared by the next query or action.
    @Published private(set) var notice: String?
    @Published private(set) var title = ""
    /// The list is the one from before: the machine is offline or listing it failed.
    @Published private(set) var isCached = false
    @Published private(set) var isTruncated = false
    /// No list yet, and one is being made.
    @Published private(set) var isLoading = false
    /// An open or a reveal went through: the panel goes, and focus belongs to what it opened.
    var onFinish: () -> Void = {}
    /// The user backed out (Esc, a click outside): the panel goes and focus returns.
    var onCancel: () -> Void = {}

    private let environment: LeoQuickOpenEnvironment
    private let cache: LeoQuickOpenFileCache
    private let rank: Ranker
    /// Go to Symbol: the `@` mode of this panel.
    let symbols: LeoSymbolNavigator
    private var list: LeoQuickOpenListing?
    private var subscriptions: Set<AnyCancellable> = []
    private var rankTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    /// Which ranking is the latest: an older one that finishes late is dropped.
    private var generation = 0
    /// The next ranking to land starts at the top: the query is new. One for a changed list
    /// keeps the selected file selected.
    private var resetsSelection = true

    init(
        environment: LeoQuickOpenEnvironment, cache: LeoQuickOpenFileCache,
        rank: @escaping Ranker = { await LeoPathFuzzyMatcher.rank(query: $0, paths: $1, recents: $2, limit: $3) }
    ) {
        self.environment = environment
        self.cache = cache
        self.rank = rank
        symbols = LeoSymbolNavigator(environment: environment.symbols)
        symbols.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        cache.$loaded.sink { [weak self] in self?.listChanged($0) }.store(in: &subscriptions)
        cache.$isRefreshing.sink { [weak self] in
            guard let self else { return }
            let loading = $0 && list == nil
            if loading != isLoading { isLoading = loading }
        }.store(in: &subscriptions)
        cache.$lastError.sink { [weak self] in self?.noteListError($0) }.store(in: &subscriptions)
    }

    /// The panel opens: shows the cached list at once, and lists the workspace again behind it
    /// (waited for only when there is no list yet). A machine that is offline isn't listed.
    func present() async {
        notice = nil
        isCached = environment.isHostOffline()
        if !isCached {
            if list == nil {
                await cache.refresh()
            } else {
                refreshTask = Task { [cache] in await cache.refresh() }
            }
        }
        await rankTask?.value
    }

    func setQuery(_ text: String) {
        query = text
        notice = nil
        resetsSelection = true
        startRanking()
        updateSymbols()
    }

    /// The query starts with `@`: the panel lists the current file's symbols, not files.
    var isSymbolMode: Bool {
        if case .symbols = LeoQuickOpenQuery.parse(query) { return true }
        return false
    }

    /// Waits for the listing, the ranking and the symbols now under way.
    func settled() async {
        await refreshTask?.value
        await rankTask?.value
        await symbols.settled()
    }

    func moveSelection(by delta: Int) {
        if isSymbolMode { return symbols.moveSelection(by: delta) }
        guard !rows.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), rows.count - 1)
    }

    func accept(_ target: Target) async {
        notice = nil
        // ↩ right after typing acts on what that query lists, not on the rows before it.
        await settleRanking()
        switch LeoQuickOpenQuery.parse(query) {
        case .line(let line):
            guard target != .reveal else { return }
            guard let current = environment.currentFile() else {
                notice = "No file is open to go to line \(line) in."
                return
            }
            await open(current, line: line, target: target)
        case .files(_, let line):
            guard rows.indices.contains(selectedIndex) else { return }
            let row = rows[selectedIndex]
            let file = LeoEditorFileID(host: environment.host, path: absolute(row.path))
            if target == .reveal {
                await environment.reveal(file.path)
                onFinish()
                return
            }
            guard !environment.isHostOffline() || environment.openFiles().contains(file) else {
                notice = "\(environment.machineName) is offline"
                return
            }
            await open(file, line: line, target: target, row: row)
        case .symbols:
            // ⌥↩ and ⌘↩ mean a file; a symbol is in this one.
            guard target == .editor else { return }
            do {
                if try await symbols.accept() { onFinish() }
            } catch {
                notice = LeoWorkspaceBrowserModel.message(for: error)
            }
        }
    }

    /// The panel is going without opening anything: the editor goes back to where it was.
    func cancelSymbols() {
        symbols.end(restoringScroll: true)
    }

    private func updateSymbols() {
        guard case .symbols(let text) = LeoQuickOpenQuery.parse(query) else {
            // ⌫ out of `@` (or any edit that drops it) is a way back to files.
            if symbols.isShowing { cancelSymbols() }
            return
        }
        if symbols.isShowing {
            symbols.setFilter(text)
        } else {
            symbols.begin(filter: text)
        }
    }

    // MARK: - Opening

    private func open(_ file: LeoEditorFileID, line: Int?, target: Target, row: Row? = nil) async {
        do {
            try await environment.open(file, line, target == .side)
            onFinish()
        } catch LeoFileAccessError.notFound {
            notice = Self.deletedNotice
            if let row { cache.drop(path: row.path) }
        } catch {
            notice = LeoWorkspaceBrowserModel.message(for: error)
        }
    }

    // MARK: - Ranking

    private func listChanged(_ loaded: LeoQuickOpenListing?) {
        list = loaded
        isTruncated = loaded?.isTruncated ?? false
        title = Self.title(for: environment, count: loaded?.paths.count)
        startRanking()
    }

    private func noteListError(_ error: String?) {
        isCached = environment.isHostOffline() || (error != nil && list != nil)
    }

    private static func title(for environment: LeoQuickOpenEnvironment, count: Int?) -> String {
        let base = "\(environment.workspaceName) on \(environment.machineName)"
        guard let count else { return base }
        return "\(base) · \(count.formatted()) \(count == 1 ? "file" : "files")"
    }

    /// Waits until the ranking of the latest query has landed, however many newer ones start meanwhile.
    private func settleRanking() async {
        var seen = -1
        while seen != generation {
            seen = generation
            await rankTask?.value
        }
    }

    private func startRanking() {
        rankTask?.cancel()
        generation += 1
        let token = generation
        guard case .files(let text, _) = LeoQuickOpenQuery.parse(query) else {
            // `:line` and `@symbol` list no files.
            apply([])
            rankTask = nil
            return
        }
        let paths = list?.paths ?? []
        let recents = relativeRecents()
        let rank = rank
        rankTask = Task { [weak self] in
            let ranked = await rank(text, paths, recents, Self.rowLimit)
            guard !Task.isCancelled, let self, token == generation else { return }
            apply(ranked)
        }
    }

    private func apply(_ ranked: [LeoPathFuzzyMatcher.Ranked]) {
        let modified = modifiedPaths()
        let kept = resetsSelection || !rows.indices.contains(selectedIndex) ? nil : rows[selectedIndex].path
        resetsSelection = false
        rows = ranked.map { Self.row(for: $0, isModified: modified.contains($0.path)) }
        selectedIndex = kept.flatMap { path in rows.firstIndex { $0.path == path } } ?? 0
    }

    private static func row(for ranked: LeoPathFuzzyMatcher.Ranked, isModified: Bool) -> Row {
        let path = ranked.path
        let slash = path.lastIndex(of: "/")
        return Row(
            path: path,
            name: slash.map { String(path[path.index(after: $0)...]) } ?? path,
            folder: slash.map { String(path[..<$0]) } ?? "",
            nameIndices: ranked.match?.nameIndices ?? [], folderIndices: ranked.match?.folderIndices ?? [],
            isModified: isModified, isRecent: ranked.isRecent)
    }

    // MARK: - Paths

    private var rootPrefix: String { environment.root.hasSuffix("/") ? environment.root : environment.root + "/" }

    private func absolute(_ relative: String) -> String { rootPrefix + relative }

    /// The recent files under the workspace on this machine, as list paths.
    private func relativeRecents() -> [String] {
        environment.recents().compactMap { file in
            guard file.host == environment.host, file.path.hasPrefix(rootPrefix) else { return nil }
            return String(file.path.dropFirst(rootPrefix.count))
        }
    }

    /// The workspace-relative paths the row's badges mark as changed.
    private func modifiedPaths() -> Set<String> {
        Set(environment.badges().keys.compactMap { path in
            path.hasPrefix(rootPrefix) ? String(path.dropFirst(rootPrefix.count)) : nil
        })
    }
}

extension LeoQuickOpenEnvironment {
    /// The environment for `pane`'s workspace: opens go through its editor groups, ⌥↩ to the
    /// group beside the focused one (`LeoRowPane.openToSide`).
    @MainActor static func make(
        pane: LeoRowPane, scope: LeoQuickOpenScope, machineName: String,
        isHostOffline: @escaping @MainActor () -> Bool, reveal: @escaping @MainActor (String) async -> Void
    ) -> Self {
        Self(
            host: scope.host, root: scope.path, workspaceName: (scope.path as NSString).lastPathComponent,
            machineName: machineName,
            recents: { pane.focused.recents },
            openFiles: { Set(pane.editors.compactMap { $0.document?.fileID }) },
            currentFile: { pane.focused.document?.fileID },
            badges: { pane.browser.gitBadges },
            isHostOffline: isHostOffline,
            open: { file, line, toSide in
                if toSide {
                    try await pane.openToSide(file, line: line)
                } else {
                    try await pane.focused.open(file, line: line)
                }
            },
            reveal: reveal,
            symbols: LeoSymbolEnvironment(session: { await LeoSymbolSession.make(tabs: pane.focused) }))
    }
}
