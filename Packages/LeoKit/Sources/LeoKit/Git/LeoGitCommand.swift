import Foundation

/// Builds `git` invocations as `LeoCommand` values (never shell text) for one directory.
///
/// Every argv starts with `prefix`, which pins the user config that would otherwise change
/// what the parsers see. Read-only commands add `--no-optional-locks` so polling never takes
/// `index.lock` from the agent. Every command that takes paths adds `--literal-pathspecs`
/// and puts the paths after `--`, so a file named `:(top)x`, `*` or `-rf` is just a file.
/// Revisions can't be protected by `--end-of-options` (it needs git 2.24, the minimum is
/// 2.23), so they are validated instead: a rev builder returns nil for an unsafe revision.
public struct LeoGitCommand: Sendable, Equatable {
    public let directory: String

    public init(directory: String) { self.directory = directory }

    /// The fixed argv prefix of every git command Leo runs.
    public static let prefix: [String] = [
        "git", "--no-pager",
        "-c", "color.ui=false",
        "-c", "core.quotepath=off",
        "-c", "diff.noprefix=false",
        "-c", "diff.mnemonicPrefix=false",
        "-c", "diff.relative=false",
        "-c", "log.showSignature=false",
    ]

    /// Flags that keep `diff`/`show` output plain: no external diff driver, no textconv.
    private static let plainDiff = ["--no-ext-diff", "--no-textconv"]

    /// A revision, sha, branch or range that can safely sit in an option-parsing position:
    /// non-empty, no NUL or whitespace or control characters, and not starting with `-`.
    public static func isSafeRevision(_ rev: String) -> Bool {
        guard let first = rev.unicodeScalars.first, first != "-" else { return false }
        return !rev.unicodeScalars.contains { $0.properties.isWhitespace || $0.value < 0x20 || $0.value == 0x7F }
    }

    // MARK: Assembly

    private func command(
        readOnly: Bool, literalPathspecs: Bool = false, _ arguments: [String], stdin: Data? = nil,
        timeout: Duration = LeoCommandTimeout.read, outputLimit: Int = LeoCommandOutputLimit.small
    ) -> LeoCommand {
        var argv = Self.prefix
        if readOnly { argv.append("--no-optional-locks") }
        if literalPathspecs { argv.append("--literal-pathspecs") }
        argv += arguments
        return LeoCommand(argv: argv, directory: directory, stdin: stdin, timeout: timeout, outputLimit: outputLimit)
    }

    // MARK: Reads

    public func version() -> LeoCommand { command(readOnly: true, ["version"]) }

    public func status() -> LeoCommand {
        command(
            readOnly: true, ["status", "--porcelain=v2", "-z", "--branch", "--untracked-files=all"],
            outputLimit: LeoCommandOutputLimit.status)
    }

    /// Diff of the working tree against `rev` (or against the index when `rev` is nil).
    public func diff(rev: String?, paths: [String], ignoreWhitespace: Bool) -> LeoCommand? {
        guard let revision = revisionArguments(rev) else { return nil }
        let flags = ["diff", "-M"] + Self.plainDiff + ["-U3"] + (ignoreWhitespace ? ["-w"] : [])
        return command(
            readOnly: true, literalPathspecs: true, flags + revision + ["--"] + paths,
            outputLimit: LeoCommandOutputLimit.diff)
    }

    /// The diff of an untracked file as an addition (`git diff --no-index -- /dev/null <path>`),
    /// run at the repository root with a root-relative `path`. git reads the entry itself, so a
    /// symlink is a `120000` file holding its link text (never its target), the exec bit comes out
    /// as `100755`, and binary detection is git's. It exits 1 when the files differ, which they
    /// always do. Never run it on a FIFO or device: git would block reading it.
    public func diffNoIndex(path: String) -> LeoCommand {
        command(
            readOnly: true, ["diff", "--no-index"] + Self.plainDiff + ["-U3", "--", "/dev/null", path],
            outputLimit: LeoCommandOutputLimit.diff)
    }

    public func numstat(rev: String?, paths: [String] = [], ignoreWhitespace: Bool = false) -> LeoCommand? {
        guard let revision = revisionArguments(rev) else { return nil }
        let flags = ["diff", "-M"] + Self.plainDiff + ["--numstat", "-z"] + (ignoreWhitespace ? ["-w"] : [])
        return command(
            readOnly: true, literalPathspecs: true, flags + revision + ["--"] + paths,
            outputLimit: LeoCommandOutputLimit.status)
    }

    /// `A`/`M`/`D`/`R<score>` letters per changed file (`-z`: letter, path, and the new path for a
    /// rename), the part numstat doesn't carry.
    public func nameStatus(rev: String?, ignoreWhitespace: Bool = false) -> LeoCommand? {
        guard let revision = revisionArguments(rev) else { return nil }
        let flags = ["diff", "-M"] + Self.plainDiff + ["--name-status", "-z"] + (ignoreWhitespace ? ["-w"] : [])
        return command(
            readOnly: true, literalPathspecs: true, flags + revision + ["--"], outputLimit: LeoCommandOutputLimit.status)
    }

    /// The diff one commit introduced; a merge commit shows its change against the first parent.
    public func show(commit: String) -> LeoCommand? {
        guard Self.isSafeRevision(commit) else { return nil }
        let flags = ["show", "-M", "-m", "--first-parent"] + Self.plainDiff + ["--format=", "-U3"]
        return command(readOnly: true, flags + [commit, "--"], outputLimit: LeoCommandOutputLimit.diff)
    }

    /// The tree entry for `path` at `rev` (`<mode> <type> <oid>\t<path>`, NUL terminated); no
    /// output at all means the path isn't in that revision. Presence is decided from this
    /// structured output, never from git's (translatable) messages.
    public func lsTree(rev: String, path: String) -> LeoCommand? {
        guard Self.isSafeRevision(rev) else { return nil }
        return command(readOnly: true, literalPathspecs: true, ["ls-tree", "-z", rev, "--", path])
    }

    /// Like `lsTree`, with each blob's size (`<mode> <type> <oid> <size>\t<path>`): a binary file's
    /// size without reading it.
    public func lsTreeSized(rev: String, path: String) -> LeoCommand? {
        guard Self.isSafeRevision(rev) else { return nil }
        return command(readOnly: true, literalPathspecs: true, ["ls-tree", "-z", "-l", rev, "--", path])
    }

    /// The index entries for `path` (`<mode> <oid> <stage>\t<path>`, NUL terminated): one at
    /// stage 0, or stages 1-3 while it is conflicted, or none when it isn't in the index.
    public func lsFilesStaged(path: String) -> LeoCommand {
        command(readOnly: true, literalPathspecs: true, ["ls-files", "-s", "-z", "--", path])
    }

    /// The index entries of several paths at once, as `lsFilesStaged` prints them.
    public func lsFilesStaged(paths: [String]) -> LeoCommand {
        command(readOnly: true, literalPathspecs: true, ["ls-files", "-s", "-z", "--"] + paths)
    }

    /// Everything staged against `rev` as raw entries (`:<modes> <full ids> <status>`, NUL
    /// separated; a rename as a delete and an add): with `rev`'s tree, exactly what a commit would
    /// record. It grows with what is staged, not with the repository. Read-only: unlike
    /// `write-tree`, it never takes `index.lock` from the agent.
    public func stagedRaw(against rev: String) -> LeoCommand? {
        guard Self.isSafeRevision(rev) else { return nil }
        return command(
            readOnly: true, ["diff", "--cached", "--raw", "-z", "--no-renames", "--no-abbrev", "--no-ext-diff", rev, "--"],
            outputLimit: LeoCommandOutputLimit.status)
    }

    /// An object's raw bytes (no textconv, no filters), by the oid `lsTree`/`lsFilesStaged` printed.
    public func catFileBlob(oid: String) -> LeoCommand? {
        guard Self.isObjectID(oid) else { return nil }
        return command(readOnly: true, ["cat-file", "blob", oid], outputLimit: LeoCommandOutputLimit.blob)
    }

    /// A full object id: 40 (SHA-1) or 64 (SHA-256) lowercase hex digits.
    public static func isObjectID(_ text: String) -> Bool {
        (text.utf8.count == 40 || text.utf8.count == 64) && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    public func mergeBase(_ first: String, _ second: String) -> LeoCommand? {
        guard Self.isSafeRevision(first), Self.isSafeRevision(second) else { return nil }
        return command(readOnly: true, ["merge-base", first, second])
    }

    public func showToplevel() -> LeoCommand { command(readOnly: true, ["rev-parse", "--show-toplevel"]) }

    /// The command's directory, as a path inside the repository with a trailing slash (empty at the top).
    public func showPrefix() -> LeoCommand { command(readOnly: true, ["rev-parse", "--show-prefix"]) }

    /// Exits non-zero (quietly) when `rev` doesn't name an object.
    public func verify(_ rev: String) -> LeoCommand? {
        guard Self.isSafeRevision(rev) else { return nil }
        return command(readOnly: true, ["rev-parse", "--verify", "--quiet", rev])
    }

    /// Tracked and untracked-but-not-ignored files, NUL separated.
    public func listFiles() -> LeoCommand {
        command(
            readOnly: true, ["ls-files", "-co", "--exclude-standard", "-z"], outputLimit: LeoCommandOutputLimit.fileList)
    }

    public func blame(path: String, lines: ClosedRange<Int>, rev: String) -> LeoCommand? {
        guard Self.isSafeRevision(rev) else { return nil }
        return command(
            readOnly: true, literalPathspecs: true,
            ["blame", "--no-textconv", "--porcelain", "-L", "\(lines.lowerBound),\(lines.upperBound)", rev, "--", path])
    }

    public func log(range: String, limit: Int) -> LeoCommand? {
        guard Self.isSafeRevision(range) else { return nil }
        return command(
            readOnly: true, ["log", "-z", "--format=\(LeoGitLogParser.format)", "--max-count=\(limit)", range, "--"])
    }

    public func symbolicRef(_ name: String) -> LeoCommand? {
        guard Self.isSafeRevision(name) else { return nil }
        return command(readOnly: true, ["symbolic-ref", "--quiet", "--short", name])
    }

    public func localBranches() -> LeoCommand {
        command(readOnly: true, ["for-each-ref", "--format=%(refname:short)", "refs/heads"])
    }

    /// The id of the empty tree in this repository's hash algorithm (SHA-1 or SHA-256).
    public func emptyTreeHash() -> LeoCommand {
        command(readOnly: true, ["hash-object", "-t", "tree", "--stdin"], stdin: Data())
    }

    /// The blob id each file's current bytes would have, one line per path in order. `--no-filters`
    /// keeps repository-configured clean filters (arbitrary commands) from running during a poll.
    public func hashObject(paths: [String]) -> LeoCommand {
        command(readOnly: true, ["hash-object", "--no-filters", "--"] + paths)
    }

    // MARK: Mutations (not read-only: they may take index.lock)

    /// Applies a unified patch from stdin to the index (`cached`) or the working tree.
    public func apply(patch: Data, cached: Bool, reverse: Bool) -> LeoCommand {
        command(
            readOnly: false, ["apply"] + (cached ? ["--cached"] : []) + (reverse ? ["-R"] : []) + ["--recount", "-"],
            stdin: patch)
    }

    public func add(paths: [String]) -> LeoCommand {
        command(readOnly: false, literalPathspecs: true, ["add", "--"] + paths)
    }

    /// Unstages: index back to HEAD, working tree untouched.
    public func restoreStaged(paths: [String]) -> LeoCommand {
        command(readOnly: false, literalPathspecs: true, ["restore", "--staged", "--"] + paths)
    }

    /// Discards: index and working tree both back to HEAD. Destructive.
    public func restoreToHead(paths: [String]) -> LeoCommand {
        command(readOnly: false, literalPathspecs: true, ["restore", "--source=HEAD", "--staged", "--worktree", "--"] + paths)
    }

    /// Unstages in a repository with no commits, where `restore --staged` has no HEAD to use.
    public func removeFromIndex(paths: [String]) -> LeoCommand {
        command(readOnly: false, literalPathspecs: true, ["rm", "--cached", "-q", "--"] + paths)
    }

    /// Commits the index. The message goes on stdin; `--cleanup=whitespace` keeps a `#123 fix`
    /// summary line that the default cleanup would strip as a comment.
    public func commit(message: String) -> LeoCommand {
        command(
            readOnly: false, ["commit", "--cleanup=whitespace", "-F", "-"], stdin: Data(message.utf8),
            timeout: LeoCommandTimeout.commit)
    }

    // MARK: Helpers

    /// `[rev]` when it is safe, `[]` for nil, and nil when it must be refused.
    private func revisionArguments(_ rev: String?) -> [String]? {
        guard let rev else { return [] }
        return Self.isSafeRevision(rev) ? [rev] : nil
    }
}
