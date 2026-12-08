import Foundation
import LeoKit

/// A file or folder in the workspace browser. A symlink is whatever it
/// points at: a link to a folder is a folder, anything else a file.
struct LeoWorkspaceEntry: Hashable, Sendable {
    let name: String
    /// Absolute, on the browser's host.
    let path: String
    let isFolder: Bool

    /// Hidden like Finder hides it: a dotfile.
    var isHidden: Bool { name.hasPrefix(".") }

    /// The name made safe to show: a name is as untrusted as a server's
    /// message (it could add a line or reorder the text around it).
    var displayName: String {
        let clean = LeoSFTPServerText.sanitized(name)
        return clean.isEmpty ? "\u{FFFD}" : clean
    }
}

/// One row of the browser's outline.
enum LeoWorkspaceItem: Hashable, Sendable {
    case entry(LeoWorkspaceEntry)
    /// `parent` is being listed.
    case loading(parent: String)
    /// Why `parent` can't be listed, or that the workspace is empty.
    case message(parent: String, text: String)
}

/// A window's workspace browser (B-005): an agent's workspace tree on the
/// agent's host, through `LeoFileAccess`, so local and SFTP hosts behave
/// alike. Folders are listed only when expanded and again only on
/// `reload()` -- never on a timer. Failures stay inline: a folder that
/// can't be listed shows why in place of its contents, a file that can't
/// be opened shows why in `openError`.
@MainActor final class LeoWorkspaceBrowserModel: ObservableObject {
    struct Root: Equatable, Sendable {
        let host: LeoHostID
        let agent: String
        /// The agent's workspace; nil when it reported none (or not an
        /// absolute one).
        let path: String?
    }

    /// What Browse Agent Files does next.
    enum BrowseStep: Equatable, Sendable {
        case open
        case focus
        case close
    }

    enum Folder: Equatable, Sendable {
        case loading
        /// Folders first, then names in Finder order.
        case loaded([LeoWorkspaceEntry])
        case failed(String)
    }

    enum DownloadError: LocalizedError, Equatable {
        /// The browser moved to another root after the file was dragged.
        case workspaceChanged

        var errorDescription: String? {
            switch self {
            case .workspaceChanged: "The browser moved to another workspace after this file was dragged, so it wasn’t downloaded."
            }
        }
    }

    static let noWorkspaceMessage = "This agent hasn’t reported a workspace."
    static let emptyMessage = "This folder is empty."
    /// Symlinks in one folder resolved at once, at most.
    static let symlinkStatLimit = 8

    @Published private(set) var root: Root?
    @Published private(set) var folders: [String: Folder] = [:]
    @Published private(set) var expanded: Set<String> = []
    @Published private(set) var showsHiddenFiles = false
    /// Git status by absolute path on the browser's host: a letter after each changed file's name.
    @Published private(set) var gitBadges: [String: LeoGitBadge] = [:]
    /// Every folder above a badged file (the browser root included): each shows a dot.
    private var foldersWithChanges: Set<String> = []
    @Published private(set) var openError: String?
    @Published private(set) var uploadDestination: String?
    @Published private(set) var uploadError: String?
    @Published private(set) var downloadsInFlight = 0
    @Published private(set) var downloadError: String?

    private let makeAccess: @MainActor (LeoHostID) throws -> any LeoFileAccess
    private let openInEditor: @MainActor (LeoEditorFileID) async throws -> LeoEditorOpenOutcome
    /// Open to the Side: the second editor group (`openInEditor` where there is none).
    private let openInEditorToSide: @MainActor (LeoEditorFileID) async throws -> LeoEditorOpenOutcome
    private var access: (any LeoFileAccess)?
    /// The latest listing asked for each folder; an older answer arriving
    /// after it (or after the browser was re-rooted) is dropped.
    private var pending: [String: UUID] = [:]
    /// Bumped whenever the root is replaced or closed.
    private var generation = 0
    /// The listings running on `access`, cancelled when it's retired.
    private var listings: [UUID: Task<[LeoWorkspaceEntry], Error>] = [:]
    private struct UploadJob {
        let id: UUID
        let generation: Int
        let sources: [URL]
        let directory: String
        let completion: CheckedContinuation<Void, Never>
    }
    private var uploadJobs: [UploadJob] = []
    private var uploadTask: Task<Void, Never>?

    /// `makeAccess` gives file access for a host (one per root, released
    /// when the browser closes or moves to another agent); `openFile` opens
    /// a file in the window's editor pane.
    init(
        makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess,
        openFile: @escaping @MainActor (LeoEditorFileID) async throws -> LeoEditorOpenOutcome,
        openFileToSide: (@MainActor (LeoEditorFileID) async throws -> LeoEditorOpenOutcome)? = nil
    ) {
        self.makeAccess = makeAccess
        openInEditor = openFile
        openInEditorToSide = openFileToSide ?? openFile
    }

    var isOpen: Bool { root != nil }

    /// The machines that can't be reached right now, with when each was last seen (set by the
    /// window as the registry changes, and again as time passes). Always republishes, so the
    /// navigator's "Cached N min ago" stays current.
    @Published private(set) var hostOutages: [LeoHostID: LeoOfflineHost] = [:]

    func setHostOutages(_ outages: [LeoHostID: LeoOfflineHost]) { hostOutages = outages }

    /// "Cached 4 min ago" while the root's machine is down (what the tree shows was listed
    /// before it dropped); nil while it is reachable.
    func cachedText(now: Date) -> String? {
        root.flatMap { hostOutages[$0.host] }.map { LeoOfflineText.cached($0, now: now) }
    }

    /// Where the top level's listing (or its failure) is kept.
    private var rootKey: String { root?.path ?? "" }

    var rootItems: [LeoWorkspaceItem] {
        let items = items(in: rootKey)
        guard items.isEmpty else { return items }
        return [.message(parent: rootKey, text: Self.emptyMessage)]
    }

    /// `folder`'s rows as shown: a placeholder until it's listed, its error
    /// if it couldn't be, else its entries (dotfiles only when shown).
    func items(in folder: String) -> [LeoWorkspaceItem] {
        switch folders[folder] {
        case nil, .loading: [.loading(parent: folder)]
        case let .failed(message): [.message(parent: folder, text: message)]
        case let .loaded(entries): entries.filter { showsHiddenFiles || !$0.isHidden }.map(LeoWorkspaceItem.entry)
        }
    }

    func isExpanded(_ folder: String) -> Bool { expanded.contains(folder) }

    /// Replaces the git status shown beside names. The status comes from the row's Changes model.
    func setGitBadges(_ badges: [String: LeoGitBadge]) {
        guard badges != gitBadges else { return }
        gitBadges = badges
        var folders: Set<String> = []
        for path in badges.keys {
            var parent = (path as NSString).deletingLastPathComponent
            while !parent.isEmpty, folders.insert(parent).inserted, parent != "/" {
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
        foldersWithChanges = folders
    }

    func badge(forFile path: String) -> LeoGitBadge? { gitBadges[path] }

    /// Whether anything under `path` has a git status, at any depth.
    func hasChanges(inFolder path: String) -> Bool { foldersWithChanges.contains(path) }

    /// Whether the browser is rooted at `agent`'s workspace.
    func shows(_ agent: LeoEditorAgentContext) -> Bool {
        root == Self.root(for: agent)
    }

    /// Browse Agent Files toggles: opens the browser on `agent`, focuses it
    /// when it already shows that agent, and closes it from inside.
    func browseStep(for agent: LeoEditorAgentContext, hasFocus: Bool) -> BrowseStep {
        guard shows(agent) else { return .open }
        return hasFocus ? .close : .focus
    }

    /// Roots the browser at `agent`'s workspace on its host, starting over
    /// (nothing expanded). Already showing that workspace, it reloads
    /// instead, keeping what's expanded.
    ///
    /// The new root and its access are in place before anything suspends,
    /// and every step after a suspension checks it's still current: of
    /// overlapping opens and closes the last one called wins, and each
    /// access is retired (`retire`) by whichever call replaced it --
    /// alongside the new listing, which never waits for it (an `sftp`
    /// process can be slow to go).
    func open(_ agent: LeoEditorAgentContext) async {
        let next = Self.root(for: agent)
        if next == root, access != nil {
            await reload()
            return
        }
        let previous = detach()
        root = next
        if let workspace = next.path {
            do {
                access = try makeAccess(agent.host)
                folders = [workspace: .loading]
            } catch {
                folders = [workspace: .failed(Self.message(for: error))]
            }
        } else {
            folders = ["": .failed(Self.noWorkspaceMessage)]
        }
        Task { await Self.retire(previous) }
        guard let workspace = next.path else { return }
        await load(workspace)
    }

    /// Lists `folder` the first time it's expanded (or again after it
    /// failed); after that, only `reload()` lists it. Expanded folders
    /// inside it that have no listing (a reload dropped it while `folder`
    /// was collapsed) are listed too.
    func expand(_ folder: String) async {
        guard isOpen else { return }
        expanded.insert(folder)
        switch folders[folder] {
        case nil, .failed: await load(folder)
        case .loading, .loaded: break
        }
        await loadUnlisted(in: folder)
    }

    func collapse(_ folder: String) {
        expanded.remove(folder)
    }

    /// Lists the top level and every expanded folder shown again, keeping
    /// what's expanded. Listings of folders not shown are dropped, so they
    /// are listed afresh when next expanded.
    func reload() async {
        guard isOpen, access != nil else { return }
        let shown = shownFolders(in: rootKey)
        folders = folders.filter { shown.contains($0.key) }
        await withTaskGroup(of: Void.self) { group in
            for folder in shown {
                group.addTask { await self.load(folder) }
            }
        }
    }

    /// Shown again, an expanded dotfolder whose listing a reload dropped
    /// is listed again.
    func toggleHiddenFiles() async {
        showsHiddenFiles.toggle()
        await loadUnlisted(in: rootKey)
    }

    /// Opens `path` in the editor pane (which asks first about unsaved
    /// edits); a failure shows in `openError`.
    func openFile(_ path: String, toSide: Bool = false) async {
        guard let root else { return }
        openError = nil
        do {
            let fileID = LeoEditorFileID(host: root.host, path: path)
            _ = try await (toSide ? openInEditorToSide : openInEditor)(fileID)
        } catch {
            openError = Self.message(for: error)
        }
    }

    /// Expands every folder above `path` (and shows hidden files if one of them is hidden) so
    /// its row exists. False when `path` isn't under the root, or the browser changed root while
    /// it listed.
    @discardableResult
    func reveal(_ path: String) async -> Bool {
        guard let current = root, let workspace = current.path else { return false }
        let prefix = workspace.hasSuffix("/") ? workspace : workspace + "/"
        guard path.hasPrefix(prefix) else { return false }
        let components = path.dropFirst(prefix.count).split(separator: "/").map(String.init)
        guard !components.isEmpty else { return false }
        if !showsHiddenFiles, components.contains(where: { $0.hasPrefix(".") }) { showsHiddenFiles = true }
        var folder = workspace
        for component in components.dropLast() {
            folder = (folder.hasSuffix("/") ? folder : folder + "/") + component
            await expand(folder)
            guard root == current else { return false }
        }
        return true
    }

    func dismissOpenError() {
        openError = nil
    }

    /// Uploads Finder files to the root or a shown folder. The root/access
    /// generation is checked after every suspension so a re-rooted browser
    /// never shows stale progress, errors, or listings.
    func upload(_ sourceURLs: [URL], to directory: String) async {
        guard let access, isUploadDestination(directory) else { return }
        _ = access // The queued job resolves the generation's current access when it starts.
        await withCheckedContinuation { completion in
            uploadJobs.append(UploadJob(
                id: UUID(), generation: generation, sources: sourceURLs,
                directory: directory, completion: completion
            ))
            startNextUpload()
        }
    }

    /// Identifies the current root and its access; changes whenever the
    /// browser is re-rooted or closed. A drag captures it at its start.
    var rootGeneration: Int { generation }

    /// Downloads a file the browser shows (a drag out to Finder) to
    /// `destination` on this Mac, or a numbered name beside it when that is
    /// taken, returning where it was written. Only a file listed under the
    /// current root can be downloaded, and only from the root a drag started
    /// in (`rootGeneration`, when given). While it runs, `downloadsInFlight`
    /// counts it. Any failure, a refusal included, is added to
    /// `downloadError` while the root current when it failed is still shown
    /// -- an in-flight download outlived by its root shows nothing -- and
    /// rethrown for Finder.
    @discardableResult
    func download(_ path: String, to destination: URL, fromRootGeneration expected: Int? = nil) async throws -> URL {
        let generation = self.generation
        let entry: LeoWorkspaceEntry
        let access: any LeoFileAccess
        do {
            if let expected, expected != generation { throw DownloadError.workspaceChanged }
            guard let current = self.access else { throw LeoFileAccessError.closed }
            guard let shown = shownFile(at: path) else { throw LeoFileAccessError.notFound(path: path) }
            (entry, access) = (shown, current)
        } catch {
            let name = LeoWorkspaceEntry(name: (path as NSString).lastPathComponent, path: path, isFolder: false).displayName
            reportDownloadFailure(error, name: name, generation: generation)
            throw error
        }
        downloadsInFlight += 1
        defer { if generation == self.generation { downloadsInFlight -= 1 } }
        do {
            return try await Self.export(path, to: destination, access: access)
        } catch {
            reportDownloadFailure(error, name: entry.displayName, generation: generation)
            throw error
        }
    }

    func dismissDownloadError() {
        downloadError = nil
    }

    func dismissUploadError() {
        uploadError = nil
    }

    /// Hides the browser and releases its file access (for a remote host,
    /// its `sftp` process).
    func close() async {
        await Self.retire(detach())
    }

    // MARK: - Helpers

    private static func root(for agent: LeoEditorAgentContext) -> Root {
        Root(host: agent.host, agent: agent.name ?? "", path: agent.workspace.flatMap { $0.hasPrefix("/") ? $0 : nil })
    }

    /// The old root's file access and the listings still running on it.
    private struct Detached {
        let access: (any LeoFileAccess)?
        let listings: [Task<[LeoWorkspaceEntry], Error>]
    }

    /// Clears the browser and bumps `generation`, so anything suspended
    /// under the old root drops its result. The caller retires what's
    /// returned.
    private func detach() -> Detached {
        let previous = Detached(access: access, listings: Array(listings.values))
        uploadTask?.cancel()
        uploadTask = nil
        uploadJobs.forEach { $0.completion.resume() }
        uploadJobs = []
        listings = [:]
        generation += 1
        access = nil
        root = nil
        folders = [:]
        expanded = []
        pending = [:]
        openError = nil
        uploadDestination = nil
        uploadError = nil
        downloadsInFlight = 0
        downloadError = nil
        return previous
    }

    private func startNextUpload() {
        guard uploadTask == nil, let job = uploadJobs.first,
              job.generation == generation, let access,
              isUploadDestination(job.directory) else {
            if uploadTask == nil, !uploadJobs.isEmpty {
                let stale = uploadJobs.removeFirst()
                stale.completion.resume()
                startNextUpload()
            }
            return
        }
        uploadDestination = job.directory
        uploadTask = Task { [weak self] in
            let result = await LeoFileDrop.upload(job.sources, to: job.directory, access: access)
            guard let self, !Task.isCancelled, job.generation == generation,
                  uploadJobs.first?.id == job.id else { return }
            if !result.failures.isEmpty {
                uploadError = [uploadError, result.errorMessage].compactMap { $0 }.joined(separator: "\n")
            }
            if !result.uploaded.isEmpty { await load(job.directory) }
            guard job.generation == generation, uploadJobs.first?.id == job.id else { return }
            uploadDestination = nil
            uploadJobs.removeFirst().completion.resume()
            uploadTask = nil
            startNextUpload()
        }
    }

    /// Cancels the old root's listings and closes its access at once --
    /// never waiting for them, as a hung server would never let them end.
    /// A closed access is final: what they still ask of it fails fast and
    /// reconnects nothing.
    private static func retire(_ detached: Detached) async {
        detached.listings.forEach { $0.cancel() }
        await detached.access?.close()
    }

    /// Lists every expanded folder shown under `folder` that has no listing,
    /// deepest last (each listing can reveal more).
    private func loadUnlisted(in folder: String) async {
        let generation = self.generation
        var attempted: Set<String> = []
        while generation == self.generation {
            let unlisted = shownFolders(in: folder).filter { folders[$0] == nil && !attempted.contains($0) }
            guard !unlisted.isEmpty else { return }
            attempted.formUnion(unlisted)
            await withTaskGroup(of: Void.self) { group in
                for unlistedFolder in unlisted {
                    group.addTask { await self.load(unlistedFolder) }
                }
            }
        }
    }

    private func load(_ folder: String) async {
        guard let access else { return }
        let generation = self.generation
        let request = UUID()
        pending[folder] = request
        if folders[folder] == nil { folders[folder] = .loading }
        let listing = Task { try await Self.entries(in: folder, access: access) }
        listings[request] = listing
        let result: Folder
        do {
            result = .loaded(try await listing.value)
        } catch {
            result = .failed(Self.message(for: error))
        }
        guard generation == self.generation else { return }
        listings[request] = nil
        guard pending[folder] == request else { return }
        pending[folder] = nil
        folders[folder] = result
    }

    /// `folder` plus every expanded folder under it that's shown.
    private func shownFolders(in folder: String) -> Set<String> {
        guard case let .loaded(entries) = folders[folder] else { return [folder] }
        return entries
            .filter { $0.isFolder && expanded.contains($0.path) && (showsHiddenFiles || !$0.isHidden) }
            .reduce(into: [folder]) { $0.formUnion(shownFolders(in: $1.path)) }
    }

    /// `folder`'s entries, less any name a server should never send (one
    /// that isn't a single path component). Symlinks are resolved a few at
    /// a time. Cancelled, it starts nothing more on `access`.
    private static func entries(in folder: String, access: any LeoFileAccess) async throws -> [LeoWorkspaceEntry] {
        let listed = try await access.list(folder).filter { isSingleComponent($0.name) }
        try Task.checkCancellation()
        let paths = listed.map { folder == "/" ? "/" + $0.name : folder + "/" + $0.name }
        let linkFolders = await symlinkedFolders(listed.indices.filter { listed[$0].kind == .symlink }.map { paths[$0] }, access: access)
        try Task.checkCancellation()
        return listed.indices.map { index in
            let entry = listed[index]
            let isFolder = entry.kind == .directory || (entry.kind == .symlink && linkFolders.contains(paths[index]))
            return LeoWorkspaceEntry(name: entry.name, path: paths[index], isFolder: isFolder)
        }.sorted(by: finderOrder)
    }

    private static func isSingleComponent(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
    }

    private func reportDownloadFailure(_ error: Error, name: String, generation: Int) {
        guard isOpen, generation == self.generation, !(error is CancellationError) else { return }
        let message = error is DownloadError ? error.localizedDescription : LeoFileExport.message(for: error)
        downloadError = [downloadError, "\(name): \(message)"].compactMap { $0 }.joined(separator: "\n")
    }

    /// A task-group child, so the local file's blocking writes never run
    /// on the main actor.
    private static func export(_ path: String, to destination: URL, access: any LeoFileAccess) async throws -> URL {
        try await withThrowingTaskGroup(of: URL.self) { group in
            group.addTask(priority: .userInitiated) {
                try await LeoFileExport.download(remotePath: path, to: destination, access: access)
            }
            return try await group.next()!
        }
    }

    /// The file row at `path`, if the browser shows one under its root.
    private func shownFile(at path: String) -> LeoWorkspaceEntry? {
        guard root?.path != nil else { return nil }
        for folder in shownFolders(in: rootKey) {
            for case let .entry(entry) in items(in: folder) where !entry.isFolder && entry.path == path {
                return entry
            }
        }
        return nil
    }

    private func isUploadDestination(_ directory: String) -> Bool {
        guard let workspace = root?.path else { return false }
        guard directory != workspace else { return true }
        return folders.values.contains { folder in
            guard case let .loaded(entries) = folder else { return false }
            return entries.contains { $0.isFolder && $0.path == directory }
        }
    }

    /// Which of `links` resolve to a folder, stat-ing at most
    /// `symlinkStatLimit` at once. A dangling link is a file (opening it
    /// then says it can't be found).
    private static func symlinkedFolders(_ links: [String], access: any LeoFileAccess) async -> Set<String> {
        await withTaskGroup(of: String?.self) { group in
            var remaining = links[...]
            for link in remaining.prefix(symlinkStatLimit) {
                group.addTask { await isFolder(link, access: access) ? link : nil }
            }
            remaining = remaining.dropFirst(symlinkStatLimit)
            var folders: Set<String> = []
            while let result = await group.next() {
                if let result { folders.insert(result) }
                if !Task.isCancelled, let link = remaining.popFirst() {
                    group.addTask { await isFolder(link, access: access) ? link : nil }
                }
            }
            return folders
        }
    }

    private static func isFolder(_ path: String, access: any LeoFileAccess) async -> Bool {
        (try? await access.stat(path).kind) == .directory
    }

    private static func finderOrder(_ lhs: LeoWorkspaceEntry, _ rhs: LeoWorkspaceEntry) -> Bool {
        guard lhs.isFolder == rhs.isFolder else { return lhs.isFolder }
        switch lhs.name.localizedStandardCompare(rhs.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return lhs.name < rhs.name
        }
    }

    /// One sanitized line, whatever failed. A `LeoFileAccessError` is
    /// shown as it renders itself -- already cleaned, so cleaning it again
    /// would only straighten its own quotes. Any other error's text is
    /// treated like a server's, isolated in its own direction.
    static func message(for error: Error) -> String {
        guard error is LeoFileAccessError else { return LeoSFTPServerText.isolated(error.localizedDescription) }
        return error.localizedDescription
    }
}
