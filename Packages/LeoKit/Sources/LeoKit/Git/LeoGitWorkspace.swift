import Foundation

/// One agent workspace's view of git and search on its host. It owns a runner, finds the
/// repository root, remembers the base branch, and serializes its own mutating commands so
/// two of Leo's never race. Changes, navigation and agent-edit detection all go through it;
/// none of them builds a `LeoCommand` itself.
public actor LeoGitWorkspace {
    /// How long a mutation waits before retrying once when `index.lock` is held.
    public static let lockRetryDelay: Duration = .milliseconds(500)
    public static let commitLimit = 500
    public static let fileLimit = 200_000

    let runner: any LeoCommandRunner
    /// The agent's workspace folder. It may be inside a repository rather than at its root.
    public let directory: String
    let versionCache: LeoGitVersionCache
    /// The host's file access, for what git can't show: reading untracked files into the review
    /// and deleting them on discard. Nil leaves untracked files out of changes and undeletable.
    let files: (any LeoFileAccess)?
    let sleep: @Sendable (Duration) async -> Void

    private var cachedRoot: String?
    private var cachedPrefix: String?
    private var baseRefLoaded = false
    private var cachedBaseRef: String?
    private var cachedEmptyTree: String?

    var isMutating = false
    var mutationWaiters: [CheckedContinuation<Void, Never>] = []

    public init(
        runner: any LeoCommandRunner, directory: String, versionCache: LeoGitVersionCache,
        files: (any LeoFileAccess)? = nil,
        sleep: @escaping @Sendable (Duration) async -> Void
    ) {
        self.runner = runner
        self.directory = directory
        self.versionCache = versionCache
        self.files = files
        self.sleep = sleep
    }

    // MARK: Repository

    /// Whether `directory` is inside a usable repository. Only a found repository is cached;
    /// the other states are re-checked, because `git init` or an install can fix them.
    public func repository() async throws(LeoGitError) -> LeoGitRepoState {
        if let cachedRoot { return .repository(root: cachedRoot) }
        let version: LeoGitVersion?
        do { version = try await versionCache.version(runner: runner, directory: directory) } catch {
            throw .command(error)
        }
        guard let version else { return .gitMissing }
        guard version.isSupported else { return .gitTooOld(version) }

        let result = try await execute(LeoGitCommand(directory: directory).showToplevel())
        switch result.status {
        case 0:
            var root = String(lossyUTF8: result.stdout)
            if root.hasSuffix("\n") { root.removeLast() }
            guard !root.isEmpty else { throw .parse(.malformed("empty repository root")) }
            cachedRoot = root
            return .repository(root: root)
        case 128:
            return result.stderr.contains("safe.directory") ? .unsafe : .notARepository
        default:
            throw .failed(status: result.status, stderr: result.stderr)
        }
    }

    /// `directory`'s path inside the repository, with a trailing slash; empty at the top. Status
    /// paths are relative to the repository root, so this is what to strip to key them by `directory`.
    public func workspacePrefix() async throws(LeoGitError) -> String {
        if let cachedPrefix { return cachedPrefix }
        _ = try await root()
        let result = try await execute(LeoGitCommand(directory: directory).showPrefix())
        guard result.status == 0 else { throw .failed(status: result.status, stderr: result.stderr) }
        var prefix = String(lossyUTF8: result.stdout)
        if prefix.hasSuffix("\n") { prefix.removeLast() }
        cachedPrefix = prefix
        return prefix
    }

    /// Forgets the cached repository root, for example after the folder was re-initialised.
    public func invalidateRepository() {
        cachedRoot = nil
        cachedPrefix = nil
    }

    func root() async throws(LeoGitError) -> String {
        switch try await repository() {
        case .repository(let root): return root
        case .notARepository: throw .notARepository
        case .unsafe: throw .unsafeRepository
        case .gitMissing: throw .gitMissing
        case .gitTooOld(let version): throw .gitTooOld(version)
        }
    }

    // MARK: Running

    func execute(_ command: LeoCommand) async throws(LeoGitError) -> LeoCommandResult {
        do { return try await runner.run(command) } catch { throw .command(error) }
    }

    /// Runs a git command built for the repository root. `revision` names the argument
    /// that made the builder return nil, for the error message.
    func runGit(
        revision: String? = nil, _ build: (LeoGitCommand) -> LeoCommand?
    ) async throws(LeoGitError) -> LeoCommandResult {
        let git = LeoGitCommand(directory: try await root())
        guard let command = build(git) else { throw .invalidRevision(revision ?? "") }
        return try await execute(command)
    }

    /// Like `runGit`, but any status outside `accepting` becomes `.failed`.
    func runGitChecked(
        revision: String? = nil, accepting: Set<Int32> = [0], _ build: (LeoGitCommand) -> LeoCommand?
    ) async throws(LeoGitError) -> LeoCommandResult {
        let result = try await runGit(revision: revision, build)
        guard accepting.contains(result.status) else { throw .failed(status: result.status, stderr: result.stderr) }
        return result
    }

    private func text(_ result: LeoCommandResult) -> String {
        var text = String(lossyUTF8: result.stdout)
        if text.hasSuffix("\n") { text.removeLast() }
        return text
    }

    private func parsing<T>(_ body: () throws -> T) throws(LeoGitError) -> T {
        do { return try body() } catch let error as LeoGitParseError { throw .parse(error) } catch {
            throw .parse(.malformed("\(error)"))
        }
    }

    // MARK: Status, branches

    public func status() async throws(LeoGitError) -> LeoGitStatus {
        let result = try await runGitChecked { $0.status() }
        return try parsing { try LeoGitStatusParser.parse(result.stdout) }
    }

    /// The blob id of each file's current bytes (repo-relative paths), so a poll can tell a second
    /// edit that leaves `git status` unchanged. A path git can't read (gone since `status`, a
    /// dangling link) is left out.
    /// The most argv text one `hash-object` gets, the fixed git prefix included.
    static let hashArgvBudget = 32_000
    /// What the command's own words (`hash-object --no-filters --` and the like) add to the prefix.
    private static let hashFlagsAllowance = 64

    public func worktreeOIDs(of paths: [String]) async throws(LeoGitError) -> [String: String] {
        var oids: [String: String] = [:]
        let fixed = LeoGitCommand.prefix.joined(separator: " ").utf8.count + Self.hashFlagsAllowance
        for chunk in Self.chunks(of: paths, budget: Self.hashArgvBudget - fixed) {
            oids.merge(try await hashed(chunk)) { first, _ in first }
        }
        return oids
    }

    /// One `hash-object` for the chunk; when git refuses it (one file unreadable fails the lot),
    /// file by file, so the rest still get their ids.
    private func hashed(_ paths: [String]) async throws(LeoGitError) -> [String: String] {
        let result = try await runGit { $0.hashObject(paths: paths) }
        let lines = text(result).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if result.status == 0, lines.count == paths.count { return Dictionary(uniqueKeysWithValues: zip(paths, lines)) }
        guard paths.count > 1 else { return [:] }
        var oids: [String: String] = [:]
        for path in paths { oids.merge(try await hashed([path])) { first, _ in first } }
        return oids
    }

    /// Paths in order, grouped so each group's argv text stays within `budget`.
    private static func chunks(of paths: [String], budget: Int) -> [[String]] {
        var groups: [[String]] = []
        var current: [String] = []
        var size = 0
        for path in paths {
            let cost = path.utf8.count + 1
            if !current.isEmpty, size + cost > budget {
                groups.append(current)
                current = []
                size = 0
            }
            current.append(path)
            size += cost
        }
        if !current.isEmpty { groups.append(current) }
        return groups
    }

    /// The checked-out branch, from `symbolic-ref` alone (no tree walk, unlike `status()`); nil
    /// when HEAD is detached or the folder isn't a repository.
    public func currentBranch() async throws(LeoGitError) -> String? {
        guard case .repository = try await repository() else { return nil }
        let result = try await runGit { $0.symbolicRef("HEAD") }
        guard result.status == 0, !text(result).isEmpty else { return nil }
        return text(result)
    }

    /// The branch changes are compared against: `origin/HEAD`'s target, else local `main`,
    /// else `master`. Nil when none exists. Cached for the session; `setBaseRef` overrides it.
    public func baseRef() async throws(LeoGitError) -> String? {
        if baseRefLoaded { return cachedBaseRef }
        var found: String?
        let origin = try await runGit { $0.symbolicRef("refs/remotes/origin/HEAD") }
        // origin/HEAD can name a remote branch that was never fetched or has been deleted.
        if origin.status == 0, !text(origin).isEmpty, try await resolves(text(origin)) {
            found = text(origin)
        } else {
            for name in ["main", "master"] {
                let probe = try await runGit { $0.verify("refs/heads/\(name)") }
                if probe.status == 0 {
                    found = name
                    break
                }
            }
        }
        cachedBaseRef = found
        baseRefLoaded = true
        return found
    }

    private func resolves(_ rev: String) async throws(LeoGitError) -> Bool {
        guard LeoGitCommand.isSafeRevision(rev) else { return false }
        return try await runGit(revision: rev) { $0.verify(rev) }.status == 0
    }

    public func setBaseRef(_ ref: String) throws(LeoGitError) {
        guard LeoGitCommand.isSafeRevision(ref) else { throw .invalidRevision(ref) }
        cachedBaseRef = ref
        baseRefLoaded = true
    }

    public func localBranches() async throws(LeoGitError) -> [String] {
        let result = try await runGitChecked { $0.localBranches() }
        return text(result).split(separator: "\n").map(String.init)
    }

    /// `git merge-base HEAD <base>`, or nil when the histories share no commit (or HEAD has none).
    public func mergeBase(with base: String) async throws(LeoGitError) -> String? {
        let result = try await runGit(revision: base) { $0.mergeBase("HEAD", base) }
        switch result.status {
        case 0: return text(result)
        case 1, 128: return nil
        default: throw .failed(status: result.status, stderr: result.stderr)
        }
    }

    /// The empty tree's id in this repository's hash algorithm, for diffing an unborn HEAD.
    public func emptyTree() async throws(LeoGitError) -> String {
        if let cachedEmptyTree { return cachedEmptyTree }
        let result = try await runGitChecked { $0.emptyTreeHash() }
        let id = text(result)
        guard !id.isEmpty else { throw .parse(.malformed("empty tree id")) }
        cachedEmptyTree = id
        return id
    }

    /// Whether the repository has no commits yet.
    func isHeadUnborn() async throws(LeoGitError) -> Bool {
        try await runGit { $0.verify("HEAD") }.status != 0
    }

    // MARK: Diffs and history

    public func diff(from rev: String?, paths: [String] = [], ignoreWhitespace: Bool = false) async throws(LeoGitError) -> [LeoFileDiff] {
        let result = try await runGitChecked(revision: rev) { $0.diff(rev: rev, paths: paths, ignoreWhitespace: ignoreWhitespace) }
        return try parsing { try LeoUnifiedDiffParser.parse(result.stdout) }
    }

    public func numstat(from rev: String?) async throws(LeoGitError) -> [LeoNumstatRow] {
        let result = try await runGitChecked(revision: rev) { $0.numstat(rev: rev) }
        return try parsing { try LeoGitNumstatParser.parse(result.stdout) }
    }

    /// The commits in `<mergeBase>..HEAD`, newest first, at most `commitLimit`.
    public func commits(from mergeBase: String) async throws(LeoGitError) -> [LeoGitCommit] {
        let range = "\(mergeBase)..HEAD"
        let result = try await runGitChecked(revision: range) { $0.log(range: range, limit: Self.commitLimit) }
        return try parsing { try LeoGitLogParser.parse(result.stdout) }
    }

    public func show(commit: String) async throws(LeoGitError) -> [LeoFileDiff] {
        let result = try await runGitChecked(revision: commit) { $0.show(commit: commit) }
        return try parsing { try LeoUnifiedDiffParser.parse(result.stdout) }
    }

    /// A file's bytes at `rev`; nil when the path isn't a file in that revision. A revision that
    /// doesn't resolve makes `ls-tree` fail, which throws. Presence is read from `git ls-tree`'s output, never from error text,
    /// so it holds whatever language git speaks.
    public func blob(rev: String, path: String) async throws(LeoGitError) -> Data? {
        // No separate verify (a round trip over SSH): ls-tree exits 128 on a revision that doesn't resolve.
        let listing = try await runGitChecked(revision: rev) { $0.lsTree(rev: rev, path: path) }
        // `<mode> SP <type> SP <oid> TAB <path>`: a tree or a submodule is not a file here.
        let entry = Self.records(listing.stdout).first { $0.path == path && $0.fields.count == 3 }
        guard let entry, entry.fields[1] == "blob" else { return nil }
        return try await objectBytes(entry.fields[2])
    }

    /// A file's bytes in the index; nil when it has no stage-0 entry (not staged, or conflicted:
    /// mid-merge it exists only at stages 1-3).
    public func indexBlob(path: String) async throws(LeoGitError) -> Data? {
        let listing = try await runGitChecked { $0.lsFilesStaged(path: path) }
        // `<mode> SP <oid> SP <stage> TAB <path>`
        let entry = Self.records(listing.stdout).first { $0.path == path && $0.fields.count == 3 && $0.fields[2] == "0" }
        guard let entry, entry.fields[0] != "160000" else { return nil }
        return try await objectBytes(entry.fields[1])
    }

    private func objectBytes(_ oid: String) async throws(LeoGitError) -> Data {
        try await runGitChecked(revision: oid) { $0.catFileBlob(oid: oid) }.stdout
    }

    /// The NUL-terminated `<fields...> TAB <path>` records of `ls-tree -z` / `ls-files -z`.
    static func records(_ output: Data) -> [(fields: [String], path: String)] {
        output.split(separator: 0, omittingEmptySubsequences: true).compactMap { record in
            guard let tab = record.firstIndex(of: UInt8(ascii: "\t")) else { return nil }
            let fields = LeoGitPathText.decode(record[record.startIndex..<tab]).text.split(separator: " ").map(String.init)
            return (fields, LeoGitPathText.decode(record[record.index(after: tab)...]).text)
        }
    }

    /// The newest commit that touched `lines` of `path` at HEAD; nil when blame has nothing
    /// to say (untracked file, no commits).
    public func newestCommit(path: String, lines: ClosedRange<Int>) async throws(LeoGitError) -> String? {
        let result = try await runGit { $0.blame(path: path, lines: lines, rev: "HEAD") }
        guard result.status == 0 else { return nil }
        return try parsing { try LeoGitBlameParser.parse(result.stdout) }.newestCommit
    }

    // MARK: Files and search

    /// Every file in the workspace: `git ls-files` in a repository (all of it, or with
    /// `.workspace` just the workspace folder's subtree, relative to that folder), `rg --files`
    /// otherwise.
    /// Throws `.command(.toolMissing("rg"))` outside a repository on a host without rg, so the
    /// caller can fall back to an SFTP walk.
    public func listFiles(scope: LeoFileListScope = .repository) async throws(LeoGitError) -> LeoFileList {
        let state = try await repository()
        let command: LeoCommand
        if case .repository(let root) = state {
            // git prints cwd-relative paths and lists only the cwd's subtree.
            command = LeoGitCommand(directory: scope == .workspace ? directory : root).listFiles()
        } else {
            command = LeoSearchCommand.files(directory: directory)
        }
        let result = try await execute(command)
        guard result.status == 0 else { throw .failed(status: result.status, stderr: result.stderr) }
        let decoded = result.stdout.split(separator: 0, omittingEmptySubsequences: true)
            .prefix(Self.fileLimit + 1).map { LeoGitPathText.decode($0) }
        let kept = decoded.prefix(Self.fileLimit)
        return LeoFileList(
            paths: kept.map(\.text), isTruncated: decoded.count > Self.fileLimit,
            lossyPaths: Set(kept.filter(\.isLossy).map(\.text)))
    }

    /// Project search in the workspace folder: `rg`, falling back to `git grep` inside a
    /// repository when `rg` isn't installed on the host.
    public func search(_ query: LeoSearchQuery) async throws(LeoGitError) -> LeoSearchResults {
        let result: LeoCommandResult
        do throws(LeoCommandError) {
            result = try await runner.run(LeoSearchCommand.ripgrep(query, directory: directory))
        } catch {
            guard error == .toolMissing("rg") else { throw .command(error) }
            guard case .repository = try await repository() else { throw .command(error) }
            return try await gitGrep(query)
        }
        return try collectRipgrep(result)
    }

    private func gitGrep(_ query: LeoSearchQuery) async throws(LeoGitError) -> LeoSearchResults {
        // Two runs: the lines with their first column, then every match's text (`-o`).
        let lines = try await execute(LeoSearchCommand.gitGrep(query, directory: directory))
        guard lines.status == 0 || lines.status == 1 else { throw .failed(status: lines.status, stderr: lines.stderr) }
        var parser = LeoGitGrepParser()
        try parsing { try parser.consumeLines(lines.stdout) }
        if lines.status == 0 {
            let matches = try await execute(LeoSearchCommand.gitGrep(query, directory: directory, onlyMatching: true))
            guard matches.status == 0 || matches.status == 1 else { throw .failed(status: matches.status, stderr: matches.stderr) }
            try parsing { try parser.consumeMatches(matches.stdout) }
        }
        let files = try parsing { try parser.finish() }
        return Self.capped(files)
    }

    private func collectRipgrep(_ result: LeoCommandResult) throws(LeoGitError) -> LeoSearchResults {
        // 0 = matches, 1 = none, 2 = an error somewhere (maybe with partial results).
        if result.status == 2, result.stdout.isEmpty { throw .failed(status: 2, stderr: result.stderr) }
        guard result.status <= 2 else { throw .failed(status: result.status, stderr: result.stderr) }
        var parser = LeoRipgrepJSONParser()
        let files = try parsing { try parser.consume(result.stdout) + parser.finish() }
        return Self.capped(files)
    }

    private static func capped(_ files: [LeoSearchFileResult]) -> LeoSearchResults {
        var kept: [LeoSearchFileResult] = []
        var matchCount = 0
        for file in files {
            if kept.count >= LeoSearchQuery.maxFiles || matchCount >= LeoSearchQuery.maxMatches {
                return LeoSearchResults(files: kept, isTruncated: true)
            }
            let room = LeoSearchQuery.maxMatches - matchCount
            if file.matches.count > room {
                kept.append(LeoSearchFileResult(path: file.path, pathIsLossy: file.pathIsLossy, matches: Array(file.matches.prefix(room))))
                return LeoSearchResults(files: kept, isTruncated: true)
            }
            kept.append(file)
            matchCount += file.matches.count
        }
        return LeoSearchResults(files: kept, isTruncated: false)
    }
}
