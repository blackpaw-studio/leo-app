import Combine
import Foundation
import LeoKit

/// Where the diff view was scrolled to, kept across refreshes.
struct LeoChangesScrollAnchor: Equatable, Sendable {
    var path: String
    var line: Int
}

/// One agent row's review: the scope and its change set, what has been looked at, the comments,
/// and the refresh machinery that keeps them current. It owns no views. The row's `LeoRowPane`
/// holds it for as long as the row lives.
///
/// Refreshes come from opening, the agent leaving Working, a save in this row, ⌘R, and a 3 s status
/// poll while Changes is visible and the agent is Working. A poll that sees nothing new costs one
/// `git status`. Every refresh keeps the selection, the scroll anchor and the expanded regions.
@MainActor final class LeoChangesModel: ObservableObject {
    enum Phase: Equatable {
        /// Nothing loaded yet (not opened, or the machine had nothing to ask).
        case idle
        case loading
        case ready
        /// Not a repository, or git is missing, too old or refuses the folder.
        case notRepository
        /// git is missing or too old on the machine, or the row has no folder: the message says which.
        case unavailable(String)
        case noWorkspace
        case failed(String)
    }

    enum RefreshReason: Equatable {
        case open, agentIdle, manual, poll, scope
        /// The toolbar's totals only: status and the change list, no diffs. What a row nobody opened does.
        case totals
        /// "Show All": the files past the list's limit are fetched now; the rest keep what they have.
        case showAll
        /// A file in this row was saved; `path` is repository-relative.
        case save(path: String)
    }

    @Published var phase: Phase = .idle
    @Published private(set) var changeSet: LeoChangeSet?
    /// What the user asked for. A fallback shows another one: see `effectiveScope`.
    @Published private(set) var scope: LeoDiffScope = .allChanges
    @Published private(set) var hideWhitespace = false
    /// The last refresh could not reach the machine; what is shown is the cache.
    @Published private(set) var isStale = false
    /// The agent's machine is connected, as the machine registry says; false is offline whatever the last refresh did.
    @Published private(set) var isConnected = true
    /// Diffs are being fetched.
    @Published var isLoading = false
    /// Git status per repo-relative path, from the last probe: the Files navigator's badges and the
    /// navigator rows' orange dots.
    @Published var gitBadges: [String: LeoGitBadge] = [:]
    /// Whether the diff collapses long unchanged runs (the scope menu's toggle; on by default).
    @Published private(set) var collapsesUnchanged = true
    @Published var selectedPath: String?
    @Published var scrollAnchor: LeoChangesScrollAnchor?
    /// Region ids the user expanded, per file. The view defines them.
    @Published var expandedRegions: [String: Set<Int>] = [:]
    /// The box the reviewer just opened, waiting for the diff view to give it the caret. View state
    /// only (the boxes themselves are comments in the shared review); not published, so taking it
    /// back doesn't announce a change.
    var focusRequest: UUID?
    /// The review this window shares with every other window on the agent.
    let session: LeoReviewSession
    /// Stage, unstage, commit and discard (the Uncommitted scope's light git).
    let git: LeoChangesGitController
    /// Undo Turn and Redo (the `.turn` scope).
    let turnUndo: LeoTurnUndoController

    let dependencies: LeoChangesDependencies
    var root: String?
    /// The agent's recorded turns; nil while the daemon records none.
    @Published var turnList: LeoTurnList?
    /// The folder a turn's paths are relative to, as its git reports it.
    var turnRoot: String?
    /// The newest turn-list request; an older answer is dropped.
    var turnListGeneration = 0
    /// The request whose answer `turnList` holds.
    var turnListPublished = 0
    /// Where the row's folder sits inside the repository (`git rev-parse --show-prefix`): empty at the top, else ends in a slash.
    @Published var rootPrefix = ""
    /// Sizes of loaded binaries, for their Viewed keys.
    private(set) var binarySizes: [String: LeoBinarySizes] = [:]
    /// The merge-base the last All changes load found; the Commit submenu lists `mergeBase..HEAD`.
    private(set) var knownMergeBase: String?
    /// The base the last All changes load compared against.
    private(set) var knownBase: String?
    /// The file count of the last All changes load, for the scope menu.
    private(set) var allChangesCount: Int?
    private var lastProbe: LeoChangesProbe?
    private var lastHead: String?
    /// Paths whose diffs were listed but not fetched yet (a fetch failed or was overtaken): the next
    /// refresh fetches them whatever the list says.
    private(set) var unloaded: Set<String> = []
    /// "Show All" was pressed for this list: the 1,000-file cap is off until the scope or whitespace changes.
    private var showsAllFiles = false
    private var listSignatures: [String: LeoChangesMerge.Signature] = [:]
    private var isOpen = false
    /// The row is gone: nothing builds a runner or fetches again, whatever trigger was already queued.
    private(set) var isStopped = false
    private var isVisible = false
    private var isOnScreen = false
    private var hasKnownWorkspace = false
    /// The folder last reported for the row; a different one is another tree.
    private var lastWorkspace: String?
    /// Read for the toolbar's totals without anyone opening Files or Changes: totals only, never the diffs.
    private var isWatching = false
    /// A turn ended or the machine came back while the row was off screen: its totals are due when it returns.
    private var totalsMissed = false
    /// The agent is Working (the commit form's note).
    @Published private(set) var isAgentWorking = false
    private(set) var generation = 0
    private var loadTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    /// Redraws the cache's age while offline.
    private var ageTask: Task<Void, Never>?
    /// The clock the cache's age reads; a capture moves it.
    var now: @Sendable () -> Date
    #if DEBUG
    /// Capture fixtures only: each diff batch (one file) waits this long, so a capture can catch the list loading.
    var debugBatchDelay: Duration?

    /// Capture fixtures only: the machine drops, and the cache reads as `minutes` old.
    func debugSimulateOffline(cacheAgeMinutes minutes: Double) {
        let offset = minutes * 60
        now = { Date().addingTimeInterval(offset) }
        connectionChanged(false)
    }
    #endif
    private var pendingTriggers = 0
    private var subscriptions: Set<AnyCancellable> = []

    init(_ dependencies: LeoChangesDependencies) {
        self.dependencies = dependencies
        now = dependencies.now
        session = dependencies.session
        git = LeoChangesGitController(dependencies: dependencies)
        turnUndo = LeoTurnUndoController(dependencies: dependencies)
        git.attach(to: self)
        turnUndo.attach(to: self)
        session.attach()
        // This window's views redraw when the shared review changes.
        session.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        git.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        turnUndo.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        dependencies.agentWorking.sink { [weak self] in self?.agentWorkingChanged($0) }.store(in: &subscriptions)
        dependencies.documentSaves.sink { [weak self] in self?.documentSaved($0) }.store(in: &subscriptions)
        dependencies.connection.removeDuplicates().sink { [weak self] in self?.connectionChanged($0) }.store(in: &subscriptions)
        dependencies.workspace.removeDuplicates().sink { [weak self] in self?.workspaceChanged($0) }.store(in: &subscriptions)
        dependencies.turnChanges.sink { [weak self] in self?.triggerTurns() }.store(in: &subscriptions)
    }

    deinit {
        loadTask?.cancel()
        pollTask?.cancel()
        ageTask?.cancel()
    }

    var viewed: LeoViewedSet { session.viewed }
    var draft: LeoReviewDraft { session.draft }
    var draftIssue: String? { session.draftIssue }
    var sendStatus: LeoReviewSender.Status { session.sendStatus }
    var isSendEnabled: Bool { session.isSendEnabled }
    func cancelQueue() { session.cancelQueue() }
    func dismissSendNotice() { session.dismissSendNotice() }

    var files: [LeoChangedFile] { changeSet?.files ?? [] }
    /// The first `LeoChangesFileLimit.maxFiles` files: what the navigator lists.
    var visibleFiles: [LeoChangedFile] { fileLimit.shown }
    /// Files left off the list for its limit; the scope line still counts them.
    var hiddenFileCount: Int { fileLimit.hidden }
    /// The list cut at its limit: what is shown, fetched and waited on.
    var fileLimit: LeoChangesFileLimit { LeoChangesFileLimit.apply(files, limit: showsAllFiles ? .max : LeoChangesFileLimit.maxFiles) }

    // MARK: File navigation

    /// Where the selected file sits in the navigator's order (the capped list).
    var fileNavigation: LeoChangedFileNavigation {
        LeoChangedFileNavigation(paths: visibleFiles.map(\.path), current: selectedPath)
    }

    /// The previous file in the list; nothing at the first. Only `selectedPath` changes: the diff
    /// and the navigator both follow it.
    func selectPreviousFile() {
        if let previous = fileNavigation.previous { selectedPath = previous }
    }

    func selectNextFile() {
        if let next = fileNavigation.next { selectedPath = next }
    }

    func select(path: String) { selectedPath = path }

    // MARK: Offline

    /// The machine can't be reached, by its connection state or because a command couldn't run: what
    /// is shown is the cache, and nothing that writes works.
    var isOffline: Bool { !isConnected || isStale }

    /// "Can't reach Dionysus. Showing changes as of 4 min ago…"; nil while reachable or with nothing cached.
    var offlineBanner: (title: String, detail: String)? {
        guard isOffline, let set = changeSet else { return nil }
        return LeoChangesOffline.banner(machine: git.machineName, age: LeoChangesOffline.ageText(capturedAt: set.capturedAt, now: now()))
    }

    /// "as of 4 min ago · cached": the scope card's second line while offline.
    var cachedSubtitle: String? {
        guard isOffline, let set = changeSet else { return nil }
        return LeoChangesOffline.cachedText(capturedAt: set.capturedAt, now: now())
    }

    // MARK: Loading

    /// How many diffs have arrived while the rest are still being fetched; nil when none are waiting.
    var loadProgress: LeoChangesLoadProgress? {
        let shown = visibleFiles
        guard isLoading, shown.contains(where: { $0.state == .listed }) else { return nil }
        return LeoChangesLoadProgress(done: shown.filter { $0.state != .listed }.count, total: shown.count)
    }
    /// Files in the shown set that have uncommitted edits (a status entry for a file outside the set doesn't count).
    var uncommittedFileCount: Int { files.filter { hasUncommittedEdits($0.path) }.count }
    var totals: LeoChangeTotals { changeSet?.totals ?? LeoChangeTotals(fileCount: 0, additions: 0, deletions: 0) }

    /// What the diff really is. All changes with no merge-base or no base branch shows the
    /// uncommitted diff, so the review message says so instead of naming a base it never used.
    var effectiveScope: LeoDiffScope { changeSet?.fallback == nil ? scope : .uncommitted }

    // MARK: Inputs

    /// The Changes tab or navigator was opened: load, and keep current from now on.
    func open() async {
        guard !isStopped else { return }
        isOpen = true
        updatePolling()
        triggerTurns()
        await refresh(.open)
    }

    /// The row is the one the window shows. With a folder, it reads the totals as soon as it is, so the toolbar has
    /// them before anyone opens Files or Changes. Diffs and the poll wait for one of those (`open`).
    func setOnScreen(_ onScreen: Bool) {
        isOnScreen = onScreen
        if onScreen, totalsMissed, isWatching, !isOpen {
            totalsMissed = false
            trigger(.totals)
        }
        startIfReady()
    }

    private func workspaceChanged(_ workspace: String?) {
        let moved = workspace != nil && lastWorkspace != nil && workspace != lastWorkspace
        if let workspace { lastWorkspace = workspace }
        hasKnownWorkspace = workspace != nil
        if moved {
            forgetTree()
            triggerTurns()
            if isOpen { trigger(.open) } else if isWatching { refreshTotals() }
        }
        startIfReady()
    }

    /// Another folder is another tree: what was found about the old one (its root, its changes) would be
    /// resolved against the new one. Read again, from the root.
    private func forgetTree() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        root = nil
        rootPrefix = ""
        turnRoot = nil
        // The old tree's turn list still reads there (worktrees share commits), and answers on the way are its.
        turnList = nil
        turnListGeneration += 1
        turnListPublished = turnListGeneration
        changeSet = nil
        listSignatures = [:]
        unloaded = []
        showsAllFiles = false
        lastProbe = nil
        lastHead = nil
        gitBadges = [:]
        phase = .idle
    }

    /// Reads the totals once, for a row on screen that has a folder. The conditions are read again when the turn
    /// runs: the window sets a new row's visibility just after the row is made.
    private func startIfReady() {
        guard canStartOnItsOwn else { return }
        Task { [weak self] in
            guard let self, canStartOnItsOwn else { return }
            isWatching = true
            await refresh(.totals)
        }
    }

    private var canStartOnItsOwn: Bool { !isStopped && !isOpen && !isWatching && isOnScreen && hasKnownWorkspace }

    /// A turn ended or the machine came back on a row nobody opened: its totals, now if it is on screen, else
    /// when it returns.
    private func refreshTotals() {
        guard isOnScreen else {
            totalsMissed = true
            return
        }
        trigger(.totals)
    }

    /// Whether Changes is on screen; the poll only runs while it is.
    func setVisible(_ visible: Bool) {
        isVisible = visible
        updatePolling()
    }

    func refresh(_ reason: RefreshReason = .manual) async {
        guard !isStopped else { return }
        // A poll never interrupts a load that is already running.
        if reason == .poll, loadTask != nil { return }
        generation += 1
        let current = generation
        loadTask?.cancel()
        let task = Task<Void, Never> { [weak self] in await self?.perform(reason, generation: current) }
        loadTask = task
        await task.value
        if generation == current { loadTask = nil }
    }

    func setScope(_ newScope: LeoDiffScope) async {
        guard newScope != scope else { return }
        scope = newScope
        await restart()
    }

    func setCollapsesUnchanged(_ collapses: Bool) {
        if collapses != collapsesUnchanged { collapsesUnchanged = collapses }
    }

    /// "Compare with…": All changes against `ref` from now on.
    func setBase(_ ref: String) async {
        guard let source = dependencies.source() else { return }
        do {
            try await source.setBase(ref)
        } catch {
            handle(error, generation: generation)
            return
        }
        scope = .allChanges
        await restart()
    }

    /// What the scope menu lists besides the scopes: the branch's commits and the local branches.
    /// Empty (not an error) while the machine can't be asked.
    func scopeChoices() async -> (commits: [LeoGitCommit], branches: [String]) {
        guard let source = dependencies.source() else { return ([], []) }
        var commits: [LeoGitCommit] = []
        if let mergeBase = knownMergeBase { commits = (try? await source.commits(from: mergeBase)) ?? [] }
        let branches = (try? await source.localBranches()) ?? []
        return (commits, branches)
    }

    /// The index's signature for the commit form, when the source can commit; nil when it can't
    /// be read (Commit then says it couldn't check what's staged, rather than guess).
    private static func indexSignature(of source: any LeoChangesSource) async -> String? {
        guard let git = source as? any LeoChangesGitActions else { return nil }
        return try? await git.indexSignature()
    }

    /// "and 37 more · Show All": lifts the cap for this list and fetches only the files past it.
    func showAllFiles() async {
        guard !isStopped, !showsAllFiles else { return }
        showsAllFiles = true
        objectWillChange.send()
        await refresh(.showAll)
    }

    func setHideWhitespace(_ hide: Bool) async {
        guard hide != hideWhitespace else { return }
        hideWhitespace = hide
        await restart()
    }

    /// "Load anyway" on a file too large to load by itself.
    func loadAnyway(_ path: String) async {
        guard !isStopped, let set = changeSet, let file = set.files.first(where: { $0.path == path && $0.state == .large }),
            let source = activeSource()
        else { return }
        do {
            let loaded = try await source.fileDiffs([file], in: set, hideWhitespace: hideWhitespace, includeLarge: true)
            guard let current = changeSet, current.scope == set.scope else { return }
            replace(loaded, in: current)
            await finish(loaded: loaded, source: source)
        } catch {
            handle(error, generation: generation)
        }
    }

    /// Ends every task and subscription: the row is going away.
    func stop() {
        guard !isStopped else { return }
        isStopped = true
        loadTask?.cancel()
        pollTask?.cancel()
        ageTask?.cancel()
        loadTask = nil
        pollTask = nil
        ageTask = nil
        subscriptions.removeAll()
        session.detach()
        dependencies.teardown()
    }

    // MARK: Triggers

    private func agentWorkingChanged(_ working: Bool) {
        let wasWorking = isAgentWorking
        isAgentWorking = working
        updatePolling()
        guard wasWorking, !working else { return }
        triggerTurns()
        if isOpen { trigger(.agentIdle) } else if isWatching { refreshTotals() }
    }

    /// The machine registry's word on the connection. Coming back refreshes: what was cached may have moved.
    private func connectionChanged(_ connected: Bool) {
        let wasConnected = isConnected
        isConnected = connected
        updateAgeTicker()
        guard connected, !wasConnected else { return }
        triggerTurns()
        if isOpen { trigger(.manual) } else if isWatching { refreshTotals() }
    }

    /// While offline the cache's age ("4 min ago") is redrawn once a minute.
    private func updateAgeTicker() {
        guard !isStopped, isOffline else {
            ageTask?.cancel()
            ageTask = nil
            return
        }
        guard ageTask == nil else { return }
        ageTask = Task { [weak self, sleep = dependencies.sleep] in
            while !Task.isCancelled {
                do { try await sleep(LeoChangesDependencies.ageInterval) } catch { return }
                guard let self, !Task.isCancelled else { return }
                objectWillChange.send()
            }
        }
    }

    private func documentSaved(_ file: LeoEditorFileID) {
        guard isOpen, file.host == dependencies.host, let root,
            let path = LeoGitHeadBlobSource.relativePath(of: file.path, root: root, isLocal: file.host == .local)
        else { return }
        trigger(.save(path: path))
    }

    /// Starts a refresh a notification asked for.
    private func trigger(_ reason: RefreshReason) {
        pendingTriggers += 1
        Task { @MainActor [weak self] in
            defer { self?.pendingTriggers -= 1 }
            await self?.refresh(reason)
        }
    }

    /// The turns are another tree's now: the shown one is read again, from the new root.
    func reloadTurn() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        turnRoot = nil
        changeSet = nil
        listSignatures = [:]
        unloaded = []
        showsAllFiles = false
        lastProbe = nil
        phase = .idle
        if isOpen { trigger(.open) }
    }

    /// Reads the turn list again, once Changes has been opened.
    private func triggerTurns() {
        guard isOpen else { return }
        pendingTriggers += 1
        Task { @MainActor [weak self] in
            defer { self?.pendingTriggers -= 1 }
            await self?.refreshTurns()
        }
    }

    /// Whether the status poll is running.
    var isPolling: Bool { pollTask != nil }

    /// Waits for every refresh a save or the agent going idle started, and the load in flight, so a
    /// test can say that something did not happen without guessing how long to wait.
    func settle() async {
        // A poll that was just let go (its sleep ended) resumes on the main actor's next turn and
        // has no load yet: one turn first, so everything already queued runs before this looks.
        await Task.yield()
        while pendingTriggers > 0 || loadTask != nil { await Task.yield() }
        await git.settle()
    }

    private func updatePolling() {
        guard !isStopped, isOpen, isVisible, isAgentWorking else {
            pollTask?.cancel()
            pollTask = nil
            return
        }
        guard pollTask == nil else { return }
        pollTask = Task { [weak self, sleep = dependencies.sleep] in
            while !Task.isCancelled {
                do { try await sleep(LeoChangesDependencies.pollInterval) } catch { return }
                guard let self, !Task.isCancelled else { return }
                await refresh(.poll)
            }
        }
    }

    // MARK: Refresh

    /// Different diffs than what is shown: forget what was loaded and list again.
    private func restart() async {
        changeSet = nil
        listSignatures = [:]
        unloaded = []
        showsAllFiles = false
        lastProbe = nil
        await refresh(.scope)
    }

    private func perform(_ reason: RefreshReason, generation current: Int) async {
        // A poll waits for the connection; opening, saving and Retry Now still try.
        if reason == .poll, !isConnected { return }
        if shownTurn != nil { return await performTurn(reason, generation: current) }
        guard !isStopped, let source = dependencies.source() else { return sourceIsMissing() }
        if changeSet == nil { phase = .loading }
        isLoading = true
        defer { if current == generation { isLoading = false } }
        do {
            // The root is looked up once; a repository doesn't move under its row.
            if root == nil {
                guard let found = try await source.repositoryRoot() else {
                    guard current == generation else { return }
                    phase = .notRepository
                    return
                }
                let prefix = try await source.workspacePrefix()
                guard current == generation else { return }
                rootPrefix = prefix
                root = found
            }
            // Read before status: anything staged between the two makes the signature the older, so
            // a commit is refused rather than record more than the scope line counts.
            let shownIndex = scope == .uncommitted ? await Self.indexSignature(of: source) : nil
            let probe = try await source.probe(skipping: Set(files.filter { $0.state == .large }.map(\.path)))
            guard current == generation else { return }
            if gitBadges != probe.badges { gitBadges = probe.badges }
            git.receive(probe, indexSignature: shownIndex)
            if reason == .poll, probe == lastProbe, unloaded.isEmpty {
                setStale(false)
                return
            }
            let list = try await source.changeList(scope, hideWhitespace: hideWhitespace)
            guard current == generation else { return }
            // The probe and head count as seen only once every diff they promised has landed, so a
            // failed or overtaken load is retried by the next poll even if status stays put.
            let completed = try await load(
                list, reason: reason, headMoved: lastHead != probe.head, bytesMoved: probe.pathsWhoseBytesMoved(since: lastProbe),
                source: source, generation: current)
            guard completed, current == generation else { return }
            lastProbe = probe
            lastHead = probe.head
        } catch {
            handle(error, generation: current)
        }
    }

    /// The row has no git to ask: no folder yet, or its machine has no runner.
    func sourceIsMissing() {
        if !dependencies.hasWorkspace() {
            if changeSet == nil { phase = .noWorkspace }
        } else {
            setStale(true)
        }
    }

    func load(
        _ list: LeoChangeSet, reason: RefreshReason, headMoved: Bool, bytesMoved: Set<String>, source: any LeoChangesSource,
        generation current: Int
    ) async throws -> Bool {
        let forceAll: Bool
        // A file edited again keeps its status line and often its line counts, so its blob id is what says it moved.
        var forced: Set<String> = unloaded.union(bytesMoved)
        switch reason {
        case .poll: forceAll = headMoved
        case .save(let path):
            forceAll = headMoved
            forced.insert(path)
        case .open, .agentIdle, .manual, .scope: forceAll = true
        case .showAll, .totals: forceAll = false
        }
        let merged = LeoChangesMerge.merge(
            list: list.files, previous: files, previousSignatures: listSignatures, forceAll: forceAll, forced: forced)
        listSignatures = merged.signatures
        // Past the limit a file stays listed (with its numstat totals): nobody sees it, so nothing fetches it.
        let allowed = Set(LeoChangesFileLimit.apply(list.files, limit: showsAllFiles ? .max : LeoChangesFileLimit.maxFiles).shown.map(\.path))
        let toLoad = merged.toLoad.filter { allowed.contains($0.path) }
        unloaded = Set(toLoad.map(\.path))
        publish(list, files: merged.display)
        // Totals only: the list is what they count. The diffs wait for Files or Changes to be opened, and the
        // probe stays unseen so that load is a full one.
        if reason == .totals { return false }

        var loaded: [LeoChangedFile] = []
        #if DEBUG
        let batchFiles = debugBatchDelay == nil ? max(1, dependencies.batchFiles) : 1
        #else
        let batchFiles = max(1, dependencies.batchFiles)
        #endif
        for start in stride(from: 0, to: toLoad.count, by: batchFiles) {
            let batch = Array(toLoad[start..<min(start + batchFiles, toLoad.count)])
            #if DEBUG
            if let delay = debugBatchDelay { try await Task.sleep(for: delay) }
            #endif
            let result = try await loadBatch(batch, in: list, source: source)
            guard current == generation, let shown = changeSet else { return false }
            replace(result, in: shown)
            unloaded.subtract(result.map(\.path))
            loaded += result
        }
        guard current == generation else { return false }
        await finish(loaded: loaded, source: source)
        return true
    }

    /// One `git diff` for the batch; when git can't produce it, file by file, so one bad file
    /// shows as failed and the rest still load.
    private func loadBatch(_ batch: [LeoChangedFile], in list: LeoChangeSet, source: any LeoChangesSource) async throws -> [LeoChangedFile] {
        do {
            return try await source.fileDiffs(batch, in: list, hideWhitespace: hideWhitespace, includeLarge: false)
        } catch let error as LeoGitError {
            guard Self.isPerFile(error) else { throw error }
            guard batch.count == 1, let file = batch.first else {
                var out: [LeoChangedFile] = []
                for file in batch { out += try await loadBatch([file], in: list, source: source) }
                return out
            }
            return [LeoChangedFile(diff: file.diff, state: .failed(Self.describe(error)), additions: file.additions, deletions: file.deletions)]
        }
    }

    private static func isPerFile(_ error: LeoGitError) -> Bool {
        switch error {
        case .command(.outputTooLarge), .failed, .parse: true
        default: false
        }
    }

    private func publish(_ list: LeoChangeSet, files: [LeoChangedFile]) {
        let paths = Set(files.map(\.path))
        changeSet = LeoChangeSet(
            scope: list.scope, base: list.base, mergeBase: list.mergeBase, head: list.head, fallback: list.fallback, files: files,
            capturedAt: list.capturedAt)
        if let selected = selectedPath, !paths.contains(selected) { selectedPath = nil }
        let kept = expandedRegions.filter { paths.contains($0.key) }
        if kept.count != expandedRegions.count { expandedRegions = kept }
        knownMergeBase = list.fallback == nil ? (list.mergeBase ?? knownMergeBase) : nil
        if let base = list.base { knownBase = base }
        if list.scope == .allChanges, list.fallback == nil { allChangesCount = files.count }
        phase = .ready
        setStale(false)
    }

    private func replace(_ updated: [LeoChangedFile], in set: LeoChangeSet) {
        let byPath = Dictionary(updated.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        publish(set, files: set.files.map { byPath[$0.path] ?? $0 })
    }

    /// After diffs landed: binary sizes and comments re-anchored. Viewed marks are never pruned: one counts
    /// only while its content matches, and another window may still show the content it was made at.
    private func finish(loaded: [LeoChangedFile], source: any LeoChangesSource) async {
        for file in loaded where file.state == .loaded && file.diff.isBinary {
            if let set = changeSet { binarySizes[file.path] = await source.binarySizes(of: file, in: set) }
        }
        reanchorComments()
        git.diffsLoaded(loaded.map(\.path))
    }

    func handle(_ error: Error, generation current: Int) {
        guard current == generation else { return }
        guard changeSet == nil else {
            setStale(true)
            return
        }
        guard let gitError = error as? LeoGitError else {
            phase = .failed(Self.describe(error))
            return
        }
        switch gitError {
        case .notARepository, .unsafeRepository:
            phase = .notRepository
        case .gitMissing, .gitTooOld:
            phase = .unavailable(LeoChangesEmptyState.message(for: gitError, machine: git.machineName) ?? "git is unavailable")
        case .command:
            phase = .idle
            setStale(true)
        default:
            phase = .failed(Self.describe(error))
        }
    }

    /// Stale means the last command couldn't reach the machine; the age ticker follows offline.
    func setStale(_ stale: Bool) {
        guard stale != isStale else { return }
        isStale = stale
        updateAgeTicker()
    }

    static func describe(_ error: Error) -> String {
        guard let error = error as? LeoGitError else { return error.localizedDescription }
        switch error {
        case .failed(_, let stderr): return stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        case .command(.outputTooLarge): return "The diff is too large to load"
        default: return "\(error)"
        }
    }

    static func describe(draftError error: Error) -> String {
        switch error {
        case LeoReviewDraftError.corrupt: "Your saved review drafts couldn't be read. The file was set aside."
        case LeoReviewDraftError.unreadable(let message): "Review drafts couldn't be saved or read: \(message)"
        default: "Review drafts couldn't be saved or read: \(error.localizedDescription)"
        }
    }
}

/// How many of a change set's diffs have arrived.
struct LeoChangesLoadProgress: Equatable {
    var done: Int
    var total: Int
}
