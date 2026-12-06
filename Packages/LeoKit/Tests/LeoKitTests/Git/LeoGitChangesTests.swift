import Foundation
import Testing

@testable import LeoKit

/// An in-memory `LeoFileAccess`: lists entries without following links, serves regular-file
/// contents, records reads and removals.
actor LeoFakeFiles: LeoFileAccess {
    struct Node: Sendable {
        var kind: LeoFileKind
        var size: UInt64
    }

    private var contents: [String: Data]
    private var nodes: [String: Node]
    private(set) var removed: [String] = []
    private(set) var reads: [String] = []

    init(_ contents: [String: Data] = [:], nodes: [String: Node] = [:]) {
        self.contents = contents
        var all = nodes
        for (path, data) in contents { all[path] = Node(kind: .file, size: UInt64(data.count)) }
        self.nodes = all
    }

    func list(_ path: String) async throws -> [LeoFileEntry] {
        nodes.compactMap { key, node in
            guard (key as NSString).deletingLastPathComponent == path else { return nil }
            return LeoFileEntry(name: (key as NSString).lastPathComponent, kind: node.kind, size: node.size, modified: .distantPast)
        }
    }

    func stat(_ path: String) async throws -> LeoFileStat { throw LeoFileAccessError.notFound(path: path) }
    func homeDirectory() async throws -> String { "/home" }

    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents {
        reads.append(path)
        guard let data = contents[path] else { throw LeoFileAccessError.notFound(path: path) }
        return LeoFileContents(data: data, stat: LeoFileStat(kind: .file, size: UInt64(data.count), modified: .distantPast, permissions: 0o644))
    }

    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        throw LeoFileAccessError.unavailable(reason: "read only")
    }

    func remove(_ path: String) async throws {
        removed.append(path)
        contents[path] = nil
        nodes[path] = nil
    }

    func close() async {}
}

struct LeoGitChangesTests {
    static let patchA = """
        diff --git a/a.txt b/a.txt
        index 111..222 100644
        --- a/a.txt
        +++ b/a.txt
        @@ -1,2 +1,2 @@
         one
        -two
        +TWO

        """

    /// A stable fake object id for a `rev:path` key.
    static func oid(_ key: String) -> String {
        let hex = key.utf8.map { String(format: "%02x", $0) }.joined()
        return String((hex + String(repeating: "0", count: 40)).prefix(40))
    }

    /// What `git diff --no-index -- /dev/null <path>` prints for a new file of `lines`.
    static func addedPatch(_ path: String, _ lines: [String], mode: String = "100644", noNewline: Bool = false) -> String {
        var text = "diff --git a/\(path) b/\(path)\nnew file mode \(mode)\nindex 0000000..1111111\n--- /dev/null\n+++ b/\(path)\n"
        text += "@@ -0,0 +1,\(lines.count) @@\n" + lines.map { "+\($0)\n" }.joined()
        return noNewline ? text + "\\ No newline at end of file\n" : text
    }

    /// A fake repository host. Each answer can be overridden; everything else succeeds quietly.
    struct Host {
        var status = "# branch.oid 0123456789abcdef0123456789abcdef01234567\0# branch.head feat\0"
        var numstat = "1\t1\ta.txt\0"
        var nameStatus = "M\0a.txt\0"
        var patch = LeoGitChangesTests.patchA
        var mergeBase = LeoCommandResult.ok("mb123\n")
        var headExists = true
        var commitPatch = LeoGitChangesTests.patchA
        var blobs: [String: String] = [:]
        /// `git diff --no-index -- /dev/null <path>` output per path; anything else is a one-line add.
        var noIndex: [String: String] = [:]

        func runner() -> LeoFakeCommandRunner {
            let host = self
            return LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
                switch command.kind {
                case "version": return .ok(LeoGitWorkspaceTests.version)
                case "rev-parse":
                    if command.argv.contains("--verify") {
                        let target = command.argv.last ?? ""
                        return .ok(status: target == "HEAD" && !host.headExists ? 1 : 0)
                    }
                    return .ok("/repo\n")
                case "symbolic-ref": return .ok(status: 1)
                case "merge-base": return host.mergeBase
                case "hash-object": return .ok("4b825dc\n")
                case "status": return LeoCommandResult(status: 0, stdout: Data(host.status.utf8), stderr: "")
                case "show": return .ok(host.commitPatch)
                case "ls-tree":
                    // argv: ... ls-tree -z <rev> -- <path>
                    let key = "\(command.argv[command.argv.count - 3]):\(command.argv.last ?? "")"
                    guard host.blobs[key] != nil else { return .ok() }
                    return LeoCommandResult(status: 0, stdout: Data("100644 blob \(LeoGitChangesTests.oid(key))\t\(command.argv.last ?? "")\0".utf8), stderr: "")
                case "ls-files":
                    let key = ":0:\(command.argv.last ?? "")"
                    guard host.blobs[key] != nil else { return .ok() }
                    return LeoCommandResult(status: 0, stdout: Data("100644 \(LeoGitChangesTests.oid(key)) 0\t\(command.argv.last ?? "")\0".utf8), stderr: "")
                case "cat-file":
                    guard let key = host.blobs.keys.first(where: { LeoGitChangesTests.oid($0) == command.argv.last }) else { return .ok(status: 128) }
                    return .ok(host.blobs[key] ?? "")
                case "diff":
                    if command.argv.contains("--no-index") {
                        let path = command.argv.last ?? ""
                        return .ok(host.noIndex[path] ?? LeoGitChangesTests.addedPatch(path, ["x"]), status: 1)
                    }
                    if command.argv.contains("--numstat") { return LeoCommandResult(status: 0, stdout: Data(host.numstat.utf8), stderr: "") }
                    if command.argv.contains("--name-status") { return LeoCommandResult(status: 0, stdout: Data(host.nameStatus.utf8), stderr: "") }
                    return .ok(host.patch)
                default: return .ok()
                }
            }
        }
    }

    static func workspace(
        _ runner: LeoFakeCommandRunner, files: LeoFakeFiles = LeoFakeFiles()
    ) -> LeoGitWorkspace {
        LeoGitWorkspace(
            runner: runner, directory: "/repo", versionCache: LeoGitVersionCache(), files: files, sleep: { _ in })
    }

    /// The paths a patch-producing `git diff` was asked about (after `--`).
    static func diffPaths(_ command: LeoCommand) -> [String] {
        Array(command.argv.drop { $0 != "--" }.dropFirst())
    }

    static func patchCommands(_ fake: LeoFakeCommandRunner) async -> [LeoCommand] {
        await fake.commands.filter {
            $0.kind == "diff" && !$0.argv.contains("--numstat") && !$0.argv.contains("--name-status")
                && !$0.argv.contains("--no-index")
        }
    }

    // MARK: Scopes

    @Test func allChangesRunsMergeBaseDiffAndNumstat() async throws {
        let fake = Host().runner()
        let set = try await Self.workspace(fake).changes(in: .allChanges)

        let commands = await fake.commands
        let mergeBase = try #require(commands.first { $0.kind == "merge-base" })
        #expect(mergeBase.argv.suffix(2) == ["HEAD", "main"])
        let numstat = try #require(commands.first { $0.argv.contains("--numstat") })
        #expect(numstat.argv.contains("mb123"))
        let patch = try #require(await Self.patchCommands(fake).first)
        #expect(patch.argv.contains("mb123") && patch.argv.contains("-U3") && patch.argv.contains("-M"))
        #expect(Self.diffPaths(patch) == ["a.txt"])

        #expect(set.scope == .allChanges && set.base == "main" && set.mergeBase == "mb123")
        #expect(set.fallback == nil && set.head == .branch("feat"))
        let file = try #require(set.files.first)
        #expect(set.files.count == 1 && file.state == .loaded && file.diff.hunks.count == 1)
        #expect(file.additions == 1 && file.deletions == 1)
        #expect(set.totals == LeoChangeTotals(fileCount: 1, additions: 1, deletions: 1))
    }

    @Test func changeListHasNoHunksYet() async throws {
        let fake = Host().runner()
        let set = try await Self.workspace(fake).changeList(in: .allChanges)
        #expect(set.files.map(\.state) == [.listed])
        #expect(set.files.first?.diff.hunks.isEmpty == true)
        #expect(set.files.first?.diff.status == .modified)
        #expect(await Self.patchCommands(fake).isEmpty, "the list never runs the full diff")
    }

    @Test func statusLettersComeFromNameStatus() async throws {
        var host = Host()
        host.numstat = "3\t0\tnew.txt\0" + "0\t4\tgone.txt\0" + "0\t0\t\0old.txt\0moved.txt\0"
        host.nameStatus = "A\0new.txt\0D\0gone.txt\0R100\0old.txt\0moved.txt\0"
        let set = try await Self.workspace(host.runner()).changeList(in: .allChanges)
        let byPath = Dictionary(uniqueKeysWithValues: set.files.map { ($0.path, $0.diff) })
        #expect(byPath["new.txt"]?.status == .added)
        #expect(byPath["gone.txt"]?.status == .deleted)
        #expect(byPath["moved.txt"]?.status == .renamed && byPath["moved.txt"]?.oldPath == "old.txt")
    }

    @Test func hideWhitespaceAddsW() async throws {
        let hidden = Host().runner()
        _ = try await Self.workspace(hidden).changes(in: .allChanges, hideWhitespace: true)
        let hiddenDiffs = await hidden.commands.filter { $0.kind == "diff" }
        #expect(hiddenDiffs.count >= 2 && hiddenDiffs.allSatisfy { $0.argv.contains("-w") })

        let shown = Host().runner()
        _ = try await Self.workspace(shown).changes(in: .allChanges)
        #expect(await shown.commands.filter { $0.kind == "diff" }.allSatisfy { !$0.argv.contains("-w") })
    }

    @Test func noMergeBaseFallsBackToUncommitted() async throws {
        var host = Host()
        host.mergeBase = .ok(status: 1)
        let fake = host.runner()
        let set = try await Self.workspace(fake).changes(in: .allChanges)
        #expect(set.fallback == .noCommonAncestor(base: "main"))
        #expect(set.mergeBase == nil)
        let numstat = try #require(await fake.commands.first { $0.argv.contains("--numstat") })
        #expect(numstat.argv.contains("HEAD"))
        #expect(set.files.count == 1)
    }

    @Test func aMissingBaseBranchAlsoFallsBack() async throws {
        let fake = LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            switch command.kind {
            case "version": return .ok(LeoGitWorkspaceTests.version)
            case "rev-parse" where command.argv.contains("--verify"): return .ok(status: command.argv.last == "HEAD" ? 0 : 1)
            case "rev-parse": return .ok("/repo\n")
            case "symbolic-ref": return .ok(status: 1)
            case "status": return .ok("# branch.oid abc\0# branch.head topic\0")
            default: return .ok()
            }
        }
        let set = try await Self.workspace(fake).changeList(in: .allChanges)
        #expect(set.fallback == .noBaseBranch)
        #expect(set.base == nil && set.mergeBase == nil)
    }

    @Test func unbornDiffsAgainstEmptyTree() async throws {
        var host = Host()
        host.headExists = false
        host.status = "# branch.oid (initial)\0# branch.head main\0? first.txt\0"
        host.numstat = ""
        let fake = host.runner()
        let files = LeoFakeFiles(["/repo/first.txt": Data("x\n".utf8)])
        let set = try await Self.workspace(fake, files: files).changes(in: .allChanges)
        #expect(set.head == .unborn && set.mergeBase == nil && set.fallback == nil)
        let numstat = try #require(await fake.commands.first { $0.argv.contains("--numstat") })
        #expect(numstat.argv.contains("4b825dc"), "the empty tree is the old side")
        #expect(!(await fake.commands.contains { $0.kind == "merge-base" }))
        #expect(set.files.map(\.path) == ["first.txt"], "the untracked file still shows, as added")
    }

    @Test func detachedReportsShortSha() async throws {
        var host = Host()
        host.status = "# branch.oid 0123456789abcdef0123456789abcdef01234567\0# branch.head (detached)\0"
        let set = try await Self.workspace(host.runner()).changeList(in: .allChanges)
        #expect(set.head == .detached("0123456"))
        #expect(set.mergeBase == "mb123", "detached HEAD still uses merge-base(HEAD, base)")
    }

    @Test func uncommittedDiffsHeadAndSkipsMergeBase() async throws {
        let fake = Host().runner()
        let set = try await Self.workspace(fake).changes(in: .uncommitted)
        #expect(!(await fake.commands.contains { $0.kind == "merge-base" }))
        let patch = try #require(await Self.patchCommands(fake).first)
        #expect(patch.argv.contains("HEAD"))
        #expect(set.scope == .uncommitted && set.fallback == nil)
    }

    @Test func commitScopeUsesShow() async throws {
        let fake = Host().runner()
        let set = try await Self.workspace(fake).changes(in: .commit("abc1234"))
        let commands = await fake.commands
        let show = try #require(commands.first { $0.kind == "show" })
        #expect(show.argv.contains("abc1234") && show.argv.contains("--format="))
        #expect(!commands.contains { $0.kind == "merge-base" || $0.argv.contains("--numstat") })
        #expect(set.files.map(\.path) == ["a.txt"] && set.files.first?.state == .loaded)
        #expect(set.totals == LeoChangeTotals(fileCount: 1, additions: 1, deletions: 1))
    }

    @Test func aCommitScopeRefusesAnUnsafeRevision() async throws {
        let workspace = Self.workspace(Host().runner())
        await #expect(throws: LeoGitError.invalidRevision("--output=x")) { try await workspace.changeList(in: .commit("--output=x")) }
    }

    // MARK: Untracked files

    @Test(arguments: [LeoDiffScope.allChanges, .uncommitted])
    func untrackedBecomesAllAdded(scope: LeoDiffScope) async throws {
        var host = Host()
        host.status += "? new.txt\0"
        host.noIndex["new.txt"] = Self.addedPatch("new.txt", ["a", "b"])
        let fake = host.runner()
        let files = LeoFakeFiles(["/repo/new.txt": Data("a\nb\n".utf8)])
        let set = try await Self.workspace(fake, files: files).changes(in: scope)

        let file = try #require(set.files.first { $0.path == "new.txt" })
        #expect(file.diff.status == .added && file.state == .loaded)
        #expect(file.additions == 2 && file.deletions == 0)
        let hunk = try #require(file.diff.hunks.first)
        #expect(hunk.oldCount == 0 && hunk.newStart == 1 && hunk.newCount == 2)
        #expect(hunk.lines.map(\.text) == ["a", "b"] && hunk.lines.map(\.newNumber) == [1, 2])
        #expect(file.diff.newMode == "100644", "the patch builder needs the mode of an added file")
        #expect(set.totals.additions == 3, "tracked +1 and untracked +2")

        let noIndex = try #require(await fake.commands.first { $0.argv.contains("--no-index") })
        #expect(noIndex.argv.suffix(3) == ["--", "/dev/null", "new.txt"])
        #expect(noIndex.directory == "/repo", "run at the repository root, with a root-relative path")
        #expect(await files.reads.isEmpty, "git makes the diff; the file is never read through file access")
    }

    @Test func theListDefersUntrackedContent() async throws {
        var host = Host()
        host.status += "? new.txt\0"
        let fake = host.runner()
        let files = LeoFakeFiles(["/repo/new.txt": Data("a\n".utf8)])
        let set = try await Self.workspace(fake, files: files).changeList(in: .uncommitted)
        let file = try #require(set.files.first { $0.path == "new.txt" })
        #expect(file.state == .listed && file.diff.hunks.isEmpty && file.diff.status == .added)
        #expect(!(await fake.commands.contains { $0.argv.contains("--no-index") }))
    }

    @Test func anUntrackedSymlinkShowsItsLinkTextNotItsTarget() async throws {
        var host = Host()
        host.status += "? creds\0"
        host.noIndex["creds"] = Self.addedPatch("creds", ["../outside.txt"], mode: "120000", noNewline: true)
        let files = LeoFakeFiles(nodes: ["/repo/creds": .init(kind: .symlink, size: 14)])
        let set = try await Self.workspace(host.runner(), files: files).changes(in: .uncommitted)
        let file = try #require(set.files.first { $0.path == "creds" })
        #expect(file.diff.newMode == "120000" && file.state == .loaded)
        #expect(file.diff.hunks.first?.lines.first?.text == "../outside.txt")
        #expect(await files.reads.isEmpty)
    }

    @Test func aFifoIsListedReadOnlyAndNeverGivenToGit() async throws {
        var host = Host()
        host.status += "? pipe\0"
        let fake = host.runner()
        let files = LeoFakeFiles(nodes: ["/repo/pipe": .init(kind: .other, size: 0)])
        let set = try await Self.workspace(fake, files: files).changes(in: .uncommitted)
        let file = try #require(set.files.first { $0.path == "pipe" })
        #expect(file.state == .failed("Not a regular file"))
        #expect(!(await fake.commands.contains { $0.argv.contains("--no-index") }), "git would block on a FIFO")
        #expect(await files.reads.isEmpty)
    }

    @Test func untrackedFilesAreLeftOutOfACommitScope() async throws {
        var host = Host()
        host.status += "? new.txt\0"
        let files = LeoFakeFiles(["/repo/new.txt": Data("a\n".utf8)])
        let fake = host.runner()
        let set = try await Self.workspace(fake, files: files).changes(in: .commit("abc1234"))
        #expect(set.files.map(\.path) == ["a.txt"])
        #expect(!(await fake.commands.contains { $0.argv.contains("--no-index") }))
    }

    @Test func untrackedBinaryIsBinary() async throws {
        var host = Host()
        host.status += "? blob.bin\0"
        host.noIndex["blob.bin"] =
            "diff --git a/blob.bin b/blob.bin\nnew file mode 100644\nindex 0000000..2222222\nBinary files /dev/null and b/blob.bin differ\n"
        let files = LeoFakeFiles(["/repo/blob.bin": Data([0x89, 0x50, 0x00, 0x47])])
        let set = try await Self.workspace(host.runner(), files: files).changes(in: .uncommitted)
        let file = try #require(set.files.first { $0.path == "blob.bin" })
        #expect(file.diff.isBinary && file.diff.hunks.isEmpty && file.state == .loaded)
        #expect(file.additions == nil)
    }

    @Test func untrackedOverTwoMegabytesIsLargeUntilLoadedAnyway() async throws {
        var host = Host()
        host.status += "? huge.txt\0"
        let fake = host.runner()
        let files = LeoFakeFiles(nodes: ["/repo/huge.txt": .init(kind: .file, size: UInt64(LeoChangesLoad.maxFileBytes + 1))])
        let workspace = Self.workspace(fake, files: files)
        let set = try await workspace.changes(in: .uncommitted)
        let file = try #require(set.files.first { $0.path == "huge.txt" })
        #expect(file.state == .large && file.diff.hunks.isEmpty)
        #expect(!(await fake.commands.contains { $0.argv.contains("--no-index") }))

        let loaded = try await workspace.fileDiffs([file], in: set, includeLarge: true)
        #expect(loaded.first?.state == .loaded && loaded.first?.diff.hunks.isEmpty == false)
    }

    @Test func untrackedWithoutTrailingNewlineKeepsTheMarker() async throws {
        var host = Host()
        host.status += "? n.txt\0"
        host.noIndex["n.txt"] = Self.addedPatch("n.txt", ["a\r", "b"], noNewline: true)
        let files = LeoFakeFiles(["/repo/n.txt": Data("a\r\nb".utf8)])
        let set = try await Self.workspace(host.runner(), files: files).changes(in: .uncommitted)
        let lines = try #require(set.files.first { $0.path == "n.txt" }?.diff.hunks.first?.lines)
        #expect(lines.map(\.kind) == [.added, .added, .noNewlineMarker])
        #expect(lines.first?.text == "a\r", "a CR stays on the line")
    }

    @Test func aLossyUntrackedNameIsListedButNeverReadOrGivenToGit() async throws {
        let host = Host()
        let status = Data(host.status.utf8) + Data("? v".utf8) + Data([0xFF]) + Data(".txt".utf8) + Data([0])
        let fake = LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            command.kind == "status" ? LeoCommandResult(status: 0, stdout: status, stderr: "") : try await host.runner().run(command)
        }
        let files = LeoFakeFiles()
        let set = try await Self.workspace(fake, files: files).changes(in: .uncommitted)
        let lossy = try #require(set.files.first { $0.path.contains("\u{FFFD}") })
        if case .failed = lossy.state {} else { Issue.record("expected .failed, got \(lossy.state)") }
        #expect(await files.reads.isEmpty)
        #expect(!(await fake.commands.contains { $0.argv.contains("--no-index") }))
    }

    // MARK: Batching and large files

    @Test func largeFilesDeferredByNumstat() async throws {
        var host = Host()
        host.numstat = "1\t1\ta.txt\0" + "6000\t0\tbig.txt\0"
        host.nameStatus = "M\0a.txt\0A\0big.txt\0"
        host.patch = Self.patchA + "diff --git a/big.txt b/big.txt\nnew file mode 100644\nindex 0000000..333\n--- /dev/null\n+++ b/big.txt\n@@ -0,0 +1 @@\n+x\n"
        let fake = host.runner()
        let workspace = Self.workspace(fake)
        let set = try await workspace.changes(in: .allChanges)
        let big = try #require(set.files.first { $0.path == "big.txt" })
        #expect(big.state == .large && big.diff.hunks.isEmpty)
        #expect(await Self.patchCommands(fake).allSatisfy { !Self.diffPaths($0).contains("big.txt") })

        let loaded = try await workspace.fileDiffs([big], in: set, includeLarge: true)
        #expect(await Self.patchCommands(fake).contains { Self.diffPaths($0) == ["big.txt"] })
        #expect(loaded.first?.state == .loaded)
    }

    @Test func renamePairsStayInOneBatch() async throws {
        var host = Host()
        host.numstat = "1\t1\ta.txt\0" + "0\t0\t\0old.txt\0new.txt\0" + "1\t1\tc.txt\0"
        host.nameStatus = "M\0a.txt\0R100\0old.txt\0new.txt\0M\0c.txt\0"
        let fake = host.runner()
        _ = try await Self.workspace(fake).changes(in: .allChanges, batchSize: 2)
        let batches = await Self.patchCommands(fake).map(Self.diffPaths)
        #expect(batches.count == 2)
        #expect(batches.contains { $0.contains("old.txt") && $0.contains("new.txt") })
        #expect(batches.allSatisfy { $0.count <= 3 })
    }

    @Test func fileDiffsSkipsFilesThatAreAlreadyLoaded() async throws {
        let fake = Host().runner()
        let workspace = Self.workspace(fake)
        let list = try await workspace.changes(in: .uncommitted)
        let before = await fake.commands.count
        let again = try await workspace.fileDiffs(list.files, in: list)
        #expect(again == list.files)
        #expect(await fake.commands.count == before, "nothing pending, so git isn't run")
    }

    // MARK: Versions

    @Test func versionsFetchedOnceEach() async throws {
        var host = Host()
        host.blobs = ["mb123:a.txt": "base\n", "HEAD:a.txt": "head\n", ":0:a.txt": "index\n"]
        let fake = host.runner()
        let workspace = Self.workspace(fake)
        let set = try await workspace.changeList(in: .allChanges)
        let versions = await workspace.versions(of: "a.txt", in: set)

        for _ in 0..<2 {
            #expect(try await versions.mergeBase() == .text("base\n"))
            #expect(try await versions.head() == .text("head\n"))
            #expect(try await versions.index() == .text("index\n"))
        }
        let reads = await fake.commands.filter { $0.kind == "cat-file" }.compactMap(\.argv.last)
        #expect(reads.sorted() == [":0:a.txt", "HEAD:a.txt", "mb123:a.txt"].map(Self.oid).sorted(), "each blob read once")
    }

    @Test func versionsOfARenameReadTheOldPathOnTheBaseAndHeadSides() async throws {
        var host = Host()
        host.blobs = ["mb123:old.txt": "old\n", "HEAD:old.txt": "committed\n"]  // HEAD has no new.txt
        let fake = host.runner()
        let workspace = Self.workspace(fake)
        let set = try await workspace.changeList(in: .allChanges)
        let versions = await workspace.versions(of: "new.txt", oldPath: "old.txt", in: set)
        #expect(try await versions.mergeBase() == .text("old\n"))
        #expect(try await versions.head() == .text("committed\n"), "an uncommitted rename: HEAD still has the old name")
    }

    @Test func aCommittedRenameReadsHeadAtTheNewPath() async throws {
        var host = Host()
        host.blobs = ["mb123:old.txt": "old\n", "HEAD:new.txt": "renamed\n", "HEAD:old.txt": "stale\n"]
        let workspace = Self.workspace(host.runner())
        let set = try await workspace.changeList(in: .allChanges)
        let versions = await workspace.versions(of: "new.txt", oldPath: "old.txt", in: set)
        #expect(try await versions.head() == .text("renamed\n"))
    }

    // MARK: Discard

    @Test func discardUntrackedRemovesThroughFileAccess() async throws {
        var host = Host()
        host.status += "? dir/new.txt\0"
        let fake = host.runner()
        let files = LeoFakeFiles(["/repo/dir/new.txt": Data("a\n".utf8)])
        try await Self.workspace(fake, files: files).discard(path: "dir/new.txt")
        #expect(await files.removed == ["/repo/dir/new.txt"])
        #expect(!(await fake.commands.contains { $0.kind == "restore" }), "git is not asked to restore an untracked file")
    }

    /// The spec serializes a workspace's own mutations: an untracked discard is one (status
    /// check, then delete), so it waits for a stage already in flight instead of racing it.
    @Test func discardingAnUntrackedFileWaitsForAMutationInFlight() async throws {
        var host = Host()
        host.status += "? new.txt\0"
        let inner = host.runner()
        let gate = LeoTestGate()
        let fake = LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            if command.kind == "add" { await gate.wait() }
            return try await inner.run(command)
        }
        let files = LeoFakeFiles(["/repo/new.txt": Data("a\n".utf8)])
        let workspace = Self.workspace(fake, files: files)

        let staging = Task { try await workspace.stageFile("other.txt") }
        await fake.waitForCommands(3)  // version, rev-parse, then the add, now held at the gate
        let before = await fake.commands.count
        let discarding = Task { try await workspace.discard(path: "new.txt") }
        for _ in 0..<200 { await Task.yield() }

        #expect(await fake.commands.count == before, "the discard has not started its status check")
        #expect(await files.removed.isEmpty)

        await gate.open()
        try await staging.value
        try await discarding.value
        #expect(await files.removed == ["/repo/new.txt"])
    }

    @Test func discardingARenameRestoresBothPaths() async throws {
        let fake = Host().runner()
        try await Self.workspace(fake).discard(path: "new.txt", oldPath: "old.txt")
        let restore = try #require(await fake.commands.last)
        #expect(restore.kind == "restore" && restore.argv.contains("--source=HEAD"))
        #expect(restore.argv.suffix(3) == ["--", "old.txt", "new.txt"])
    }

    @Test func discardingARenameWithAnUnaddressableOldPathIsRefused() async throws {
        let fake = Host().runner()
        let workspace = Self.workspace(fake)
        await #expect(throws: LeoGitError.unaddressablePath("old\u{FFFD}.txt")) {
            try await workspace.discard(path: "new.txt", oldPath: "old\u{FFFD}.txt")
        }
        #expect(await fake.commands.isEmpty)
    }

    @Test func discardTrackedStillRestoresFromHead() async throws {
        let fake = Host().runner()
        let files = LeoFakeFiles()
        try await Self.workspace(fake, files: files).discard(path: "a.txt")
        #expect(await fake.commands.last?.kind == "restore")
        #expect(await files.removed.isEmpty)
    }

    @Test func discardingAnUntrackedLossyPathIsRefusedBeforeAnythingRuns() async throws {
        let fake = Host().runner()
        let files = LeoFakeFiles()
        let workspace = Self.workspace(fake, files: files)
        await #expect(throws: LeoGitError.unaddressablePath("v\u{FFFD}.txt")) { try await workspace.discard(path: "v\u{FFFD}.txt") }
        #expect(await files.removed.isEmpty)
        #expect(await fake.commands.isEmpty)
    }
}
