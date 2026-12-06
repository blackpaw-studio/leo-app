import Foundation
import Testing

@testable import LeoKit

/// An in-memory `LeoFileAccess`: serves file contents, records removals.
actor LeoFakeFiles: LeoFileAccess {
    private var contents: [String: Data]
    private(set) var removed: [String] = []
    private(set) var reads: [String] = []

    init(_ contents: [String: Data] = [:]) { self.contents = contents }

    func list(_ path: String) async throws -> [LeoFileEntry] { [] }
    func stat(_ path: String) async throws -> LeoFileStat { throw LeoFileAccessError.notFound(path: path) }
    func homeDirectory() async throws -> String { "/home" }

    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents {
        reads.append(path)
        guard let data = contents[path] else { throw LeoFileAccessError.notFound(path: path) }
        guard UInt64(data.count) <= maxBytes else {
            throw LeoFileAccessError.tooLarge(path: path, size: UInt64(data.count), limit: maxBytes)
        }
        return LeoFileContents(data: data, stat: LeoFileStat(kind: .file, size: UInt64(data.count), modified: .distantPast, permissions: 0o644))
    }

    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        throw LeoFileAccessError.unavailable(reason: "read only")
    }

    func remove(_ path: String) async throws {
        removed.append(path)
        contents[path] = nil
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
                case "show":
                    if let blob = host.blobs[command.argv.last ?? ""] { return .ok(blob) }
                    if command.argv.contains("--format=") { return .ok(host.commitPatch) }
                    return .ok(status: 128)
                case "diff":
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
        #expect(set.fallback == .noCommonAncestor(base: ""))
        #expect(set.base == nil)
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
        let fake = host.runner()
        let files = LeoFakeFiles(["/repo/new.txt": Data("a\nb\n".utf8)])
        let set = try await Self.workspace(fake, files: files).changes(in: scope)

        let file = try #require(set.files.first { $0.path == "new.txt" })
        #expect(file.diff.status == .added && file.state == .loaded)
        #expect(file.additions == 2 && file.deletions == 0)
        let hunk = try #require(file.diff.hunks.first)
        #expect(hunk.oldCount == 0 && hunk.newStart == 1 && hunk.newCount == 2)
        #expect(hunk.lines.map(\.kind) == [.added, .added])
        #expect(hunk.lines.map(\.text) == ["a", "b"] && hunk.lines.map(\.newNumber) == [1, 2])
        #expect(set.totals.additions == 3, "tracked +1 and untracked +2")
        #expect(await Self.patchCommands(fake).allSatisfy { !Self.diffPaths($0).contains("new.txt") }, "git is never asked about it")
    }

    @Test func untrackedFilesAreLeftOutOfACommitScope() async throws {
        var host = Host()
        host.status += "? new.txt\0"
        let files = LeoFakeFiles(["/repo/new.txt": Data("a\n".utf8)])
        let set = try await Self.workspace(host.runner(), files: files).changes(in: .commit("abc1234"))
        #expect(set.files.map(\.path) == ["a.txt"])
        #expect(await files.reads.isEmpty)
    }

    @Test func untrackedBinaryIsBinary() async throws {
        var host = Host()
        host.status += "? blob.bin\0"
        let files = LeoFakeFiles(["/repo/blob.bin": Data([0x89, 0x50, 0x00, 0x47])])
        let set = try await Self.workspace(host.runner(), files: files).changeList(in: .uncommitted)
        let file = try #require(set.files.first { $0.path == "blob.bin" })
        #expect(file.diff.isBinary && file.diff.hunks.isEmpty && file.state == .loaded)
        #expect(file.additions == nil)
    }

    @Test func aNulAfterTheFirst8KBDoesNotMakeAFileBinary() async throws {
        var host = Host()
        host.status += "? late.txt\0"
        var data = Data(repeating: UInt8(ascii: "a"), count: 8192)
        data.append(contentsOf: [0x0A, 0x00])
        let files = LeoFakeFiles(["/repo/late.txt": data])
        let set = try await Self.workspace(host.runner(), files: files).changeList(in: .uncommitted)
        #expect(set.files.first { $0.path == "late.txt" }?.diff.isBinary == false)
    }

    @Test func untrackedOverTwoMegabytesIsLarge() async throws {
        var host = Host()
        host.status += "? huge.txt\0"
        let files = LeoFakeFiles(["/repo/huge.txt": Data(repeating: UInt8(ascii: "a"), count: LeoChangesLoad.maxFileBytes + 1)])
        let set = try await Self.workspace(host.runner(), files: files).changeList(in: .uncommitted)
        let file = try #require(set.files.first { $0.path == "huge.txt" })
        #expect(file.state == .large && file.diff.hunks.isEmpty)
    }

    @Test func untrackedWithoutTrailingNewlineKeepsTheMarker() async throws {
        var host = Host()
        host.status += "? n.txt\0"
        let files = LeoFakeFiles(["/repo/n.txt": Data("a\r\nb".utf8)])
        let set = try await Self.workspace(host.runner(), files: files).changeList(in: .uncommitted)
        let lines = try #require(set.files.first { $0.path == "n.txt" }?.diff.hunks.first?.lines)
        #expect(lines.map(\.kind) == [.added, .added, .noNewlineMarker])
        #expect(lines.first?.text == "a\r", "a CR stays on the line")
    }

    @Test func aLossyUntrackedNameIsListedButNeverRead() async throws {
        let host = Host()
        let status = Data(host.status.utf8) + Data("? v".utf8) + Data([0xFF]) + Data(".txt".utf8) + Data([0])
        let fake = LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            command.kind == "status" ? LeoCommandResult(status: 0, stdout: status, stderr: "") : try await host.runner().run(command)
        }
        let files = LeoFakeFiles()
        let set = try await Self.workspace(fake, files: files).changeList(in: .uncommitted)
        let lossy = try #require(set.files.first { $0.path.contains("\u{FFFD}") })
        if case .failed = lossy.state {} else { Issue.record("expected .failed, got \(lossy.state)") }
        #expect(await files.reads.isEmpty)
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
        var host = Host()
        host.status += "? new.txt\0"
        let fake = host.runner()
        let files = LeoFakeFiles(["/repo/new.txt": Data("a\n".utf8)])
        let workspace = Self.workspace(fake, files: files)
        let list = try await workspace.changeList(in: .uncommitted)
        let loaded = try await workspace.fileDiffs(list.files, in: list)
        #expect(Set(loaded.map(\.path)) == ["a.txt", "new.txt"])
        #expect(loaded.allSatisfy { $0.state == .loaded })
        #expect(await Self.patchCommands(fake).map(Self.diffPaths) == [["a.txt"]])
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
        let shows = await fake.commands.filter { $0.kind == "show" }.compactMap(\.argv.last)
        #expect(shows.sorted() == [":0:a.txt", "HEAD:a.txt", "mb123:a.txt"])
    }

    @Test func versionsOfARenameReadTheOldPathOnTheBaseSide() async throws {
        var host = Host()
        host.blobs = ["mb123:old.txt": "old\n"]
        let fake = host.runner()
        let workspace = Self.workspace(fake)
        let set = try await workspace.changeList(in: .allChanges)
        let versions = await workspace.versions(of: "new.txt", oldPath: "old.txt", in: set)
        #expect(try await versions.mergeBase() == .text("old\n"))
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
