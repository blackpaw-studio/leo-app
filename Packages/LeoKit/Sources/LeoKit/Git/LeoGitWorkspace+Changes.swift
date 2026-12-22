import Foundation

/// Limits for loading a review's diffs progressively.
public enum LeoChangesLoad {
    /// Files per `git diff` batch. A rename's two paths always travel in the same batch.
    public static let batchFiles = 50
    /// Files with more changed lines than this (numstat) wait for "Load anyway".
    public static let largeChangedLines = 5_000
    /// Untracked files over this size wait for "Load anyway".
    public static let maxFileBytes = 2 << 20
    static let notRegularFileReason = "Not a regular file"
    static let unaddressableReason = "This file name can’t be used with git from Leo"
}

/// Review scopes: the list of changed files first, then their diffs in batches. Every git call
/// goes through the workspace's runner and `LeoGitCommand`; untracked files, which git has no
/// diff for, are read through the injected `LeoFileAccess` and shown as all-added diffs.
extension LeoGitWorkspace {
    // MARK: List

    /// The files a scope changes, with counts and statuses but no hunks (except untracked files
    /// and commit scopes, whose content is already in hand).
    public func changeList(in scope: LeoDiffScope, hideWhitespace: Bool = false) async throws(LeoGitError) -> LeoChangeSet {
        let status = try await status()
        let head = Self.headState(status.branch)
        if case .commit(let sha) = scope { return try await commitSet(sha, head: head) }
        if case .turn(let range) = scope { return try await turnSet(range, head: head) }

        let base = try await baseRef()
        let comparison = try await comparison(scope, head: head, base: base)
        let tracked = try await trackedFiles(against: comparison.rev, hideWhitespace: hideWhitespace)
        let untracked = await untrackedFiles(status.entries.filter { $0.kind == .untracked })
        return LeoChangeSet(
            scope: scope, base: base, mergeBase: comparison.mergeBase, head: head, fallback: comparison.fallback,
            files: tracked + untracked, capturedAt: Date())
    }

    private func commitSet(_ sha: String, head: LeoChangeHeadState) async throws(LeoGitError) -> LeoChangeSet {
        let diffs = try await show(commit: sha)
        let files = diffs.map { diff in
            let counts = Self.lineCounts(diff)
            return LeoChangedFile(diff: diff, state: .loaded, additions: counts?.added, deletions: counts?.deleted)
        }
        return LeoChangeSet(
            scope: .commit(sha), base: nil, mergeBase: nil, head: head, files: files, capturedAt: Date())
    }

    /// A turn's files: tracked paths only, since its snapshots already hold what was untracked.
    /// Never filtered by Hide Whitespace: an undo rewrites every listed file.
    private func turnSet(_ range: LeoTurnRange, head: LeoChangeHeadState) async throws(LeoGitError) -> LeoChangeSet {
        let files = try await trackedFiles(against: try Self.revision(of: range), hideWhitespace: false)
        return LeoChangeSet(
            scope: .turn(range), base: nil, mergeBase: nil, head: head, files: files, capturedAt: Date())
    }

    /// `baseline..end`. Both must be full object ids, as the daemon sends them: a name such as
    /// `HEAD`, or an empty side (git reads it as HEAD), would diff something else.
    private static func revision(of range: LeoTurnRange) throws(LeoGitError) -> String {
        for commit in [range.baseline, range.end] where !LeoGitCommand.isObjectID(commit) {
            throw .invalidRevision(commit)
        }
        return "\(range.baseline)..\(range.end)"
    }

    private struct Comparison {
        let rev: String
        let mergeBase: String?
        let fallback: LeoChangeFallback?
    }

    /// What the old side of the diff is. Unborn compares with the empty tree; All changes with no
    /// merge-base shows the uncommitted diff and says why.
    private func comparison(_ scope: LeoDiffScope, head: LeoChangeHeadState, base: String?) async throws(LeoGitError) -> Comparison {
        if head == .unborn { return Comparison(rev: try await emptyTree(), mergeBase: nil, fallback: nil) }
        guard scope == .allChanges else { return Comparison(rev: "HEAD", mergeBase: nil, fallback: nil) }
        guard let base else { return Comparison(rev: "HEAD", mergeBase: nil, fallback: .noBaseBranch) }
        guard let found = try await mergeBase(with: base) else {
            return Comparison(rev: "HEAD", mergeBase: nil, fallback: .noCommonAncestor(base: base))
        }
        return Comparison(rev: found, mergeBase: found, fallback: nil)
    }

    private func trackedFiles(against rev: String, hideWhitespace: Bool) async throws(LeoGitError) -> [LeoChangedFile] {
        let numstat = try await runGitChecked(revision: rev) { $0.numstat(rev: rev, ignoreWhitespace: hideWhitespace) }
        let names = try await runGitChecked(revision: rev) { $0.nameStatus(rev: rev, ignoreWhitespace: hideWhitespace) }
        let rows: [LeoNumstatRow]
        do { rows = try LeoGitNumstatParser.parse(numstat.stdout) } catch {
            throw .parse((error as? LeoGitParseError) ?? .malformed("\(error)"))
        }
        let statuses = Self.parseNameStatus(names.stdout)
        return rows.map { row in
            let known = statuses[row.path]
            let status = known?.status ?? (row.oldPath == nil ? .modified : .renamed)
            let diff = Self.placeholder(
                path: row.path, oldPath: row.oldPath ?? known?.oldPath, status: status, isBinary: row.added == nil)
            return LeoChangedFile(diff: diff, state: Self.listedState(row), additions: row.added, deletions: row.deleted)
        }
    }

    private static func listedState(_ row: LeoNumstatRow) -> LeoChangedFile.LoadState {
        guard LeoGitPathText.isAddressable(row.path), row.oldPath.map(LeoGitPathText.isAddressable) ?? true else {
            return .failed(LeoChangesLoad.unaddressableReason)
        }
        return (row.added ?? 0) + (row.deleted ?? 0) > LeoChangesLoad.largeChangedLines ? .large : .listed
    }

    private static func headState(_ branch: LeoGitBranchStatus) -> LeoChangeHeadState {
        switch (branch.oid, branch.head) {
        case (.initial, _): return .unborn
        case (.commit, .branch(let name)): return .branch(name)
        case (.commit(let sha), .detached): return .detached(String(sha.prefix(7)))
        }
    }

    // MARK: Untracked

    /// The untracked files as `.listed` rows (content comes with `fileDiffs`). One listing per
    /// folder says what each entry is without following links: a FIFO or device becomes a
    /// read-only "Not a regular file" row that git is never run on, and a big file waits for
    /// "Load anyway". A host with no file access shows no untracked files.
    private func untrackedFiles(_ entries: [LeoGitStatusEntry]) async -> [LeoChangedFile] {
        guard let files, !entries.isEmpty, let root = try? await root() else { return [] }
        var listings: [String: Result<[String: LeoFileEntry], LeoFileAccessError>] = [:]
        var result: [LeoChangedFile] = []
        for entry in entries where !entry.path.hasSuffix("/") {  // a nested repository, not a file
            let row = Self.placeholder(path: entry.path, oldPath: nil, status: .added, isBinary: false)
            func file(_ state: LeoChangedFile.LoadState) -> LeoChangedFile {
                LeoChangedFile(diff: row, state: state, additions: nil, deletions: nil)
            }
            guard !entry.pathIsLossy, LeoGitPathText.isAddressable(entry.path),
                let parts = try? Self.relativeComponents(entry.path)
            else {
                result.append(file(.failed(LeoChangesLoad.unaddressableReason)))
                continue
            }
            let folder = parts.dropLast().isEmpty ? root : root + "/" + parts.dropLast().joined(separator: "/")
            if listings[folder] == nil {
                do {
                    listings[folder] = .success(Dictionary(try await files.list(folder).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first }))
                } catch {
                    listings[folder] = .failure(LeoFileAccessError.wrapping(error, path: folder))
                }
            }
            switch listings[folder]! {
            case .failure(let error): result.append(file(.failed("\(error.localizedDescription)")))
            case .success(let names):
                guard let found = names[parts[parts.count - 1]] else { continue }  // gone since status
                switch found.kind {
                case .file where found.size > UInt64(LeoChangesLoad.maxFileBytes): result.append(file(.large))
                case .file, .symlink: result.append(file(.listed))
                case .other: result.append(file(.failed(LeoChangesLoad.notRegularFileReason)))
                case .directory: continue
                }
            }
        }
        return result
    }

    /// An untracked file as git itself shows it once added.
    private func untrackedDiff(_ path: String) async -> LeoChangedFile {
        let placeholder = Self.placeholder(path: path, oldPath: nil, status: .added, isBinary: false)
        func failed(_ reason: String) -> LeoChangedFile {
            LeoChangedFile(diff: placeholder, state: .failed(reason), additions: nil, deletions: nil)
        }
        guard LeoGitPathText.isAddressable(path), (try? Self.relativeComponents(path)) != nil else {
            return failed(LeoChangesLoad.unaddressableReason)
        }
        do {
            let result = try await runGitChecked(accepting: [0, 1]) { $0.diffNoIndex(path: path) }
            guard let diff = try LeoUnifiedDiffParser.parse(result.stdout).first(where: { $0.path == path }) else {
                return failed("git had no diff for this file")
            }
            let counts = Self.lineCounts(diff)
            return LeoChangedFile(diff: diff, state: .loaded, additions: counts?.added, deletions: counts?.deleted)
        } catch {
            return failed("\(error)")
        }
    }

    // MARK: Diffs

    /// Loads the diffs of `files` in one `git diff` (a rename's two paths together). Files that
    /// already have their content, and `.large` ones unless `includeLarge`, come back untouched.
    public func fileDiffs(
        _ files: [LeoChangedFile], in set: LeoChangeSet, hideWhitespace: Bool = false, includeLarge: Bool = false
    ) async throws(LeoGitError) -> [LeoChangedFile] {
        let pending = files.filter { Self.needsDiff($0, includeLarge: includeLarge) }
        guard !pending.isEmpty else { return files }
        let paths = pending.flatMap { [$0.path] + ($0.diff.oldPath.map { [$0] } ?? []) }
        let rev = try await diffRev(for: set)
        let result = try await runGitChecked(revision: rev) {
            $0.diff(rev: rev, paths: paths, ignoreWhitespace: hideWhitespace)
        }
        let parsed: [LeoFileDiff]
        do { parsed = try LeoUnifiedDiffParser.parse(result.stdout) } catch {
            throw .parse((error as? LeoGitParseError) ?? .malformed("\(error)"))
        }
        let byPath = Dictionary(parsed.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var loaded: [String: LeoChangedFile] = [:]
        for file in pending { loaded[file.path] = await loadedFile(file, diff: byPath[file.path], in: set.scope) }
        return files.map { loaded[$0.path] ?? $0 }
    }

    private static func needsDiff(_ file: LeoChangedFile, includeLarge: Bool) -> Bool {
        switch file.state {
        case .listed: true
        case .large: includeLarge
        case .loaded, .failed: false
        }
    }

    private func loadedFile(_ file: LeoChangedFile, diff: LeoFileDiff?, in scope: LeoDiffScope) async -> LeoChangedFile {
        if let diff {
            let counts = Self.lineCounts(diff)
            return LeoChangedFile(
                diff: diff, state: .loaded, additions: file.additions ?? counts?.added, deletions: file.deletions ?? counts?.deleted)
        }
        // `git diff <rev>` has nothing for an untracked file: ask git for it as an addition.
        // A turn compares two snapshots: the working tree has no say in it.
        let isTurn = if case .turn = scope { true } else { false }
        if file.diff.status == .added, files != nil, !isTurn {
            let untracked = await untrackedDiff(file.path)
            if case .loaded = untracked.state { return untracked }  // else a tracked file git had nothing to say about
        }
        return LeoChangedFile(diff: file.diff, state: .loaded, additions: file.additions, deletions: file.deletions)
    }

    private func diffRev(for set: LeoChangeSet) async throws(LeoGitError) -> String {
        if case .turn(let range) = set.scope { return try Self.revision(of: range) }
        if set.head == .unborn { return try await emptyTree() }
        return set.mergeBase ?? "HEAD"
    }

    /// The scope's change set with every diff loaded, in batches of `batchSize` files.
    public func changes(
        in scope: LeoDiffScope, hideWhitespace: Bool = false, batchSize: Int = LeoChangesLoad.batchFiles
    ) async throws(LeoGitError) -> LeoChangeSet {
        let list = try await changeList(in: scope, hideWhitespace: hideWhitespace)
        let pending = list.files.filter { Self.needsDiff($0, includeLarge: false) }
        var loaded: [String: LeoChangedFile] = [:]
        for start in stride(from: 0, to: pending.count, by: max(1, batchSize)) {
            let batch = Array(pending[start..<min(start + max(1, batchSize), pending.count)])
            for file in try await fileDiffs(batch, in: list, hideWhitespace: hideWhitespace) { loaded[file.path] = file }
        }
        return LeoChangeSet(
            scope: list.scope, base: list.base, mergeBase: list.mergeBase, head: list.head, fallback: list.fallback,
            files: list.files.map { loaded[$0.path] ?? $0 }, capturedAt: list.capturedAt)
    }

    // MARK: Versions

    /// The file's old-side, HEAD and index blobs, each fetched the first time it is read. The
    /// old side is the scope's: the merge-base, HEAD (Uncommitted and the no-ancestor fallback),
    /// nothing (unborn), the commit's parent, or the turn's baseline (whose HEAD and index are its
    /// end snapshot). `oldPath` is the pre-rename name.
    public func versions(of path: String, oldPath: String? = nil, in set: LeoChangeSet) -> LeoFileVersions {
        let basePath = oldPath ?? path
        let isCommit = if case .commit = set.scope { true } else { false }
        let isFixed = switch set.scope {
        case .commit, .turn: true
        case .allChanges, .uncommitted: false
        }
        // A turn's snapshots exist whatever HEAD is.
        let unborn = set.head == .unborn && !isFixed
        let (old, head, index): (String?, String, String?) =
            switch set.scope {
            case .commit(let sha): ("\(sha)^", sha, sha)
            case .allChanges, .uncommitted: (set.head == .unborn ? nil : (set.mergeBase ?? "HEAD"), "HEAD", nil)
            case .turn(let range): (range.baseline, range.end, range.end)
            }
        return LeoFileVersions(
            mergeBase: { [self] in
                guard let old else { return nil }
                // A root commit has no parent: that is "absent", not a bad revision.
                if isCommit, try await self.runGit({ $0.verify(old) }).status != 0 { return nil }
                return try await self.blob(rev: old, path: basePath)
            },
            head: { [self] in
                if unborn { return nil }  // no HEAD to read
                if let found = try await self.blob(rev: head, path: path) { return found }
                // An uncommitted rename: HEAD still has the file under its old name.
                guard !isFixed, let oldPath, oldPath != path else { return nil }
                return try await self.blob(rev: head, path: oldPath)
            },
            index: { [self] in
                if let index { return try await self.blob(rev: index, path: path) }
                return try await self.indexBlob(path: path)
            })
    }

    // MARK: Sizes

    /// A file's size in bytes at `rev`, from the tree (nothing is read); nil when it isn't a file there.
    public func blobSize(rev: String, path: String) async throws(LeoGitError) -> UInt64? {
        let listing = try await runGitChecked(revision: rev) { $0.lsTreeSized(rev: rev, path: path) }
        // `<mode> SP <type> SP <oid> SP+ <size> TAB <path>`; `-` for a size means it isn't a blob.
        let entry = Self.records(listing.stdout).first { $0.path == path && $0.fields.count == 4 }
        guard let entry, entry.fields[1] == "blob" else { return nil }
        return UInt64(entry.fields[3])
    }

    /// A changed binary file's size on each side it has in git: the scope's old side, and a commit's
    /// or turn's new side (the working file's size is on disk, not here). Unknown sides are nil.
    public func binarySizes(of path: String, oldPath: String? = nil, in set: LeoChangeSet) async -> LeoBinarySizes {
        let oldRev: String? =
            switch set.scope {
            case .commit(let sha): "\(sha)^"
            case .allChanges, .uncommitted: set.head == .unborn ? nil : (set.mergeBase ?? "HEAD")
            case .turn(let range): range.baseline
            }
        let newRev: String? =
            switch set.scope {
            case .commit(let sha): sha
            case .turn(let range): range.end
            case .allChanges, .uncommitted: nil
            }
        let newSize: UInt64? = if let newRev { try? await blobSize(rev: newRev, path: path) } else { nil }
        let oldSize: UInt64? = if let oldRev { try? await blobSize(rev: oldRev, path: oldPath ?? path) } else { nil }
        return LeoBinarySizes(old: oldSize, new: newSize)
    }

    // MARK: Discard

    func isUntracked(_ path: String) async throws(LeoGitError) -> Bool {
        try await status().entries.contains { $0.kind == .untracked && $0.path == path }
    }

    func removeUntracked(_ path: String) async throws(LeoGitError) {
        guard let files else { throw .failed(status: -1, stderr: "This host has no file access to delete an untracked file") }
        let absolute = try await absolutePath(path)
        do { try await files.remove(absolute) } catch {
            throw .failed(status: -1, stderr: "\(error.localizedDescription)")
        }
    }

    /// `path` (repository-relative, from status) under the root. Anything that could climb out
    /// of the repository is refused.
    private func absolutePath(_ path: String) async throws(LeoGitError) -> String {
        _ = try Self.relativeComponents(path)
        return try await root() + "/" + path
    }

    /// The components of a repository-relative path; empty, `.`/`..` ones and NULs are refused.
    private static func relativeComponents(_ path: String) throws(LeoGitError) -> [String] {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !path.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }), !path.contains("\0") else {
            throw .unaddressablePath(path)
        }
        return parts
    }

    // MARK: Helpers

    private static func placeholder(
        path: String, oldPath: String?, status: LeoFileChangeStatus, isBinary: Bool, newMode: String? = nil,
        hunks: [LeoHunk] = [], isValidUTF8: Bool = true
    ) -> LeoFileDiff {
        LeoFileDiff(
            path: path, oldPath: oldPath, status: status, similarity: nil, oldMode: nil, newMode: newMode,
            isBinary: isBinary, isSubmodule: false, hunks: hunks, isValidUTF8: isValidUTF8, oldBlob: nil, newBlob: nil)
    }

    private static func lineCounts(_ diff: LeoFileDiff) -> (added: Int, deleted: Int)? {
        guard !diff.isBinary else { return nil }
        let lines = diff.hunks.flatMap(\.lines)
        return (lines.filter { $0.kind == .added }.count, lines.filter { $0.kind == .removed }.count)
    }

    /// `git diff --name-status -z`: `M\0path\0`, and `R100\0old\0new\0` for a rename or copy.
    private static func parseNameStatus(_ data: Data) -> [String: (status: LeoFileChangeStatus, oldPath: String?)] {
        let records = data.split(separator: 0, omittingEmptySubsequences: true).map { LeoGitPathText.decode($0).text }
        var result: [String: (status: LeoFileChangeStatus, oldPath: String?)] = [:]
        var index = 0
        while index < records.count {
            let code = records[index]
            index += 1
            let isPair = code.hasPrefix("R") || code.hasPrefix("C")
            guard index + (isPair ? 1 : 0) < records.count else { break }
            if isPair {
                result[records[index + 1]] = (code.hasPrefix("R") ? .renamed : .copied, records[index])
                index += 2
            } else {
                result[records[index]] = (code.hasPrefix("A") ? .added : code.hasPrefix("D") ? .deleted : .modified, nil)
                index += 1
            }
        }
        return result
    }
}
