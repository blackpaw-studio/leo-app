import Foundation
import Testing

@testable import LeoKit

extension LeoCommand {
    /// The git subcommand (or `rg`) of a command, skipping the fixed prefix and global flags.
    var kind: String {
        if argv.first == "rg" { return "rg" }
        let rest = argv.dropFirst(LeoGitCommand.prefix.count).drop { $0.hasPrefix("--") && $0 != "--" || $0 == "-c" }
        return rest.first ?? ""
    }
}

actor LeoSleepLog {
    private(set) var durations: [Duration] = []
    func record(_ duration: Duration) { durations.append(duration) }
}

struct LeoGitWorkspaceTests {
    static let root = "/repo"
    static let version = "git version 2.47.0\n"

    /// A fake host: answers each command kind from a table, else exit 0 with no output.
    static func host(_ table: [String: LeoCommandResult] = [:], extra: @escaping @Sendable (LeoCommand) async -> LeoCommandResult? = { _ in nil })
        -> LeoFakeCommandRunner {
        var answers: [String: LeoCommandResult] = [
            "version": .ok(version), "rev-parse": .ok("\(root)\n"),
        ]
        answers.merge(table) { _, new in new }
        let fixed = answers
        return LeoFakeCommandRunner { command in
            if let custom = await extra(command) { return custom }
            return fixed[command.kind] ?? .ok()
        }
    }

    static func workspace(
        _ runner: LeoFakeCommandRunner, directory: String = "/repo/sub", cache: LeoGitVersionCache = LeoGitVersionCache(),
        sleepLog: LeoSleepLog = LeoSleepLog()
    ) -> LeoGitWorkspace {
        LeoGitWorkspace(runner: runner, directory: directory, versionCache: cache, sleep: { await sleepLog.record($0) })
    }

    // MARK: Repository state

    @Test func repositoryResolvesTheRootFromTheWorkspaceFolder() async throws {
        let fake = Self.host()
        let state = try await Self.workspace(fake).repository()
        #expect(state == .repository(root: "/repo"))
        let toplevel = try #require(await fake.commands.first { $0.argv.contains("--show-toplevel") })
        #expect(toplevel.directory == "/repo/sub", "the root is discovered from the workspace folder")
    }

    @Test func repositoryIsCachedOnceFound() async throws {
        let fake = Self.host()
        let workspace = Self.workspace(fake)
        _ = try await workspace.repository()
        _ = try await workspace.repository()
        #expect(await fake.commands.filter { $0.kind == "rev-parse" }.count == 1)
    }

    @Test func exit128IsNotARepository() async throws {
        let fake = Self.host(["rev-parse": .ok(status: 128, stderr: "fatal: not a git repository (or any of the parent directories): .git")])
        let workspace = Self.workspace(fake)
        #expect(try await workspace.repository() == .notARepository)
        await #expect(throws: LeoGitError.notARepository) { try await workspace.status() }
    }

    @Test func notARepositoryIsReCheckedBecauseGitInitCanFixIt() async throws {
        let fake = Self.host(["rev-parse": .ok(status: 128, stderr: "fatal: not a git repository")])
        let workspace = Self.workspace(fake)
        _ = try await workspace.repository()
        _ = try await workspace.repository()
        #expect(await fake.commands.filter { $0.kind == "rev-parse" }.count == 2)
    }

    @Test func safeDirectoryStderrIsUnsafe() async throws {
        let stderr = "fatal: detected dubious ownership in repository at '/repo'\nTo add an exception for this directory, call:\n\n\tgit config --global --add safe.directory /repo"
        let fake = Self.host(["rev-parse": .ok(status: 128, stderr: stderr)])
        let workspace = Self.workspace(fake)
        #expect(try await workspace.repository() == .unsafe)
        await #expect(throws: LeoGitError.unsafeRepository) { try await workspace.status() }
    }

    @Test func gitTooOldBlocksRepository() async throws {
        let fake = Self.host(["version": .ok("git version 2.22.0\n")])
        let workspace = Self.workspace(fake)
        #expect(try await workspace.repository() == .gitTooOld(LeoGitVersion(2, 22, 0)))
        await #expect(throws: LeoGitError.gitTooOld(LeoGitVersion(2, 22, 0))) { try await workspace.status() }
        #expect(await fake.commands.allSatisfy { $0.kind == "version" }, "no other command runs on a git that is too old")
    }

    @Test func missingGitIsReportedWithoutFurtherCommands() async throws {
        let fake = LeoFakeCommandRunner { (_: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in throw .toolMissing("git") }
        let workspace = Self.workspace(fake)
        #expect(try await workspace.repository() == .gitMissing)
        await #expect(throws: LeoGitError.gitMissing) { try await workspace.status() }
    }

    @Test func versionIsFetchedOncePerHost() async throws {
        let fake = Self.host()
        let cache = LeoGitVersionCache()
        let first = Self.workspace(fake, directory: "/repo/a", cache: cache)
        let second = Self.workspace(fake, directory: "/repo/b", cache: cache)
        _ = try await first.repository()
        _ = try await second.repository()
        #expect(await fake.commands.filter { $0.kind == "version" }.count == 1)
    }

    @Test func concurrentFirstCallsShareOneVersionFetch() async throws {
        let gate = LeoTestGate()
        let fake = LeoFakeCommandRunner { command in
            if command.kind == "version" { await gate.wait() }
            return command.kind == "version" ? .ok(Self.version) : .ok("\(Self.root)\n")
        }
        let cache = LeoGitVersionCache()
        let one = Self.workspace(fake, directory: "/repo/a", cache: cache)
        let two = Self.workspace(fake, directory: "/repo/b", cache: cache)
        async let first = one.repository()
        await fake.waitForCommands(1)
        async let second = two.repository()
        await gate.open()
        _ = try await (first, second)
        #expect(await fake.commands.filter { $0.kind == "version" }.count == 1)
    }

    // MARK: Commands run at the root

    @Test func repoCommandsRunFromTheRepositoryRootNotTheWorkspaceFolder() async throws {
        let fake = Self.host()
        let workspace = Self.workspace(fake)
        _ = try await workspace.status()
        let status = try #require(await fake.commands.last)
        #expect(status.kind == "status")
        #expect(status.directory == "/repo")
    }

    @Test func statusParsesThroughTheRunner() async throws {
        let data = try LeoGitFixtures.data(LeoGitFixtures.versions()[0], "status-basic.status")
        let fake = LeoFakeCommandRunner { command in
            switch command.kind {
            case "version": .ok(Self.version)
            case "rev-parse": .ok("/repo\n")
            default: LeoCommandResult(status: 0, stdout: data, stderr: "")
            }
        }
        let status = try await Self.workspace(fake).status()
        #expect(status.entries.contains { $0.path == "modify.txt" })
    }

    @Test func aFailingGitCommandSurfacesItsStatusAndStderr() async throws {
        let fake = Self.host(["status": .ok(status: 2, stderr: "boom")])
        await #expect(throws: LeoGitError.failed(status: 2, stderr: "boom")) { try await Self.workspace(fake).status() }
    }

    @Test func unsafeRevisionNeverReachesTheRunner() async throws {
        let fake = Self.host()
        let workspace = Self.workspace(fake)
        await #expect(throws: LeoGitError.invalidRevision("--output=/tmp/x")) {
            try await workspace.diff(from: "--output=/tmp/x")
        }
        await #expect(throws: LeoGitError.invalidRevision("a b")) { try await workspace.show(commit: "a b") }
        await #expect(throws: LeoGitError.invalidRevision("-x")) { try await workspace.setBaseRef("-x") }
        #expect(await fake.commands.allSatisfy { $0.kind == "version" || $0.kind == "rev-parse" })
    }

    // MARK: Base branch and merge-base

    @Test func baseRefPrefersOriginHeadThenMainThenLegacyDefault() async throws {
        // origin/HEAD wins.
        let origin = Self.host(["symbolic-ref": .ok("origin/trunk\n")])
        #expect(try await Self.workspace(origin).baseRef() == "origin/trunk")

        // No origin/HEAD: local main.
        let main = Self.host(["symbolic-ref": .ok(status: 1)]) { command in
            command.kind == "rev-parse" && command.argv.contains("refs/heads/main") ? .ok("abc\n") : nil
        }
        #expect(try await Self.workspace(main).baseRef() == "main")

        // Neither: master.
        let legacyDefault = Self.host(["symbolic-ref": .ok(status: 1)]) { command in
            guard command.argv.contains("--verify") else { return nil }
            return command.argv.contains("refs/heads/master") ? .ok("abc\n") : .ok(status: 1)
        }
        #expect(try await Self.workspace(legacyDefault).baseRef() == "master")

        // None at all.
        let none = Self.host(["symbolic-ref": .ok(status: 1)]) { command in
            command.argv.contains("--verify") ? .ok(status: 1) : nil
        }
        #expect(try await Self.workspace(none).baseRef() == nil)
    }

    @Test func aDanglingOriginHeadFallsThroughToMain() async throws {
        let fake = Self.host(["symbolic-ref": .ok("origin/gone\n")]) { command in
            guard command.argv.contains("--verify") else { return nil }
            return command.argv.contains("origin/gone") ? .ok(status: 1) : .ok("abc\n")
        }
        #expect(try await Self.workspace(fake).baseRef() == "main", "origin/HEAD names a branch that doesn't exist")
    }

    @Test func currentBranchAsksSymbolicRefAndNeverWalksStatus() async throws {
        let fake = Self.host(["symbolic-ref": .ok("feature/x\n")])
        #expect(try await Self.workspace(fake).currentBranch() == "feature/x")
        let kinds = await fake.commands.map(\.kind)
        #expect(kinds.contains("symbolic-ref"))
        #expect(!kinds.contains("status"), "status walks the tree for untracked files")
        let query = try #require(await fake.commands.first { $0.kind == "symbolic-ref" })
        #expect(query.argv.suffix(1) == ["HEAD"])
    }

    @Test func detachedHeadHasNoCurrentBranch() async throws {
        let fake = Self.host(["symbolic-ref": .ok(status: 1)])
        #expect(try await Self.workspace(fake).currentBranch() == nil)
    }

    @Test func currentBranchOutsideARepositoryIsNil() async throws {
        let fake = Self.host(["rev-parse": .ok(status: 128)])
        #expect(try await Self.workspace(fake).currentBranch() == nil)
        #expect(await !fake.commands.contains { $0.kind == "symbolic-ref" })
    }

    @Test func baseRefIsCachedAndOverridable() async throws {
        let fake = Self.host(["symbolic-ref": .ok("origin/main\n")])
        let workspace = Self.workspace(fake)
        #expect(try await workspace.baseRef() == "origin/main")
        #expect(try await workspace.baseRef() == "origin/main")
        #expect(await fake.commands.filter { $0.kind == "symbolic-ref" }.count == 1)
        try await workspace.setBaseRef("develop")
        #expect(try await workspace.baseRef() == "develop")
    }

    @Test func noMergeBaseReturnsNil() async throws {
        for status in [Int32(1), 128] {
            let fake = Self.host(["merge-base": .ok(status: status)])
            #expect(try await Self.workspace(fake).mergeBase(with: "main") == nil)
        }
        let found = Self.host(["merge-base": .ok("deadbeef\n")])
        #expect(try await Self.workspace(found).mergeBase(with: "main") == "deadbeef")
    }

    @Test func localBranchesAreOnePerLine() async throws {
        let fake = Self.host(["for-each-ref": .ok("main\nfeature/x\n")])
        #expect(try await Self.workspace(fake).localBranches() == ["main", "feature/x"])
    }

    @Test func emptyTreeIsHashedOnceAndCached() async throws {
        let fake = Self.host(["hash-object": .ok("4b825dc642cb6eb9a060e54bf8d69288fbee4904\n")])
        let workspace = Self.workspace(fake)
        #expect(try await workspace.emptyTree() == "4b825dc642cb6eb9a060e54bf8d69288fbee4904")
        _ = try await workspace.emptyTree()
        #expect(await fake.commands.filter { $0.kind == "hash-object" }.count == 1)
    }

    // MARK: Worktree blob ids

    @Test func eachPathGetsItsOwnOutputLine() async throws {
        let fake = Self.host(["hash-object": .ok("aaa\nbbb\n")])
        let oids = try await Self.workspace(fake).worktreeOIDs(of: ["a.txt", "dir/b.txt"])
        #expect(oids == ["a.txt": "aaa", "dir/b.txt": "bbb"])
    }

    @Test func noPathsRunNoCommand() async throws {
        let fake = Self.host()
        #expect(try await Self.workspace(fake).worktreeOIDs(of: []).isEmpty)
        #expect(await fake.commands.filter { $0.kind == "hash-object" }.isEmpty)
    }

    /// Thousands of changed files must not become one argv the OS (or ssh) refuses.
    @Test func manyPathsAreHashedInBoundedChunksAndAllComeBack() async throws {
        let paths = (0..<2000).map { "some/deeply/nested/directory/file-number-\($0).txt" }
        let fake = Self.host(extra: { command in
            guard command.kind == "hash-object" else { return nil }
            let files = command.argv.drop { $0 != "--" }.dropFirst()
            return .ok(files.map { "oid-of-\($0)\n" }.joined())
        })
        let oids = try await Self.workspace(fake).worktreeOIDs(of: paths)

        let commands = await fake.commands.filter { $0.kind == "hash-object" }
        #expect(oids.count == paths.count)
        #expect(oids[paths[1999]] == "oid-of-\(paths[1999])")
        #expect(commands.count > 1)
        #expect(commands.allSatisfy { $0.argv.joined(separator: " ").utf8.count <= LeoGitWorkspace.hashArgvBudget })
    }

    /// One unreadable file fails the whole `hash-object`; the rest still get ids.
    @Test func anUnreadableFileIsLeftOutAndTheOthersStillHash() async throws {
        let fake = Self.host(extra: { command in
            guard command.kind == "hash-object" else { return nil }
            let files = Array(command.argv.drop { $0 != "--" }.dropFirst())
            if files.contains("gone.txt") { return .ok(status: 128, stderr: "fatal: could not open 'gone.txt' for reading") }
            return .ok(files.map { "oid-of-\($0)\n" }.joined())
        })
        let oids = try await Self.workspace(fake).worktreeOIDs(of: ["a.txt", "gone.txt", "b.txt"])
        #expect(oids == ["a.txt": "oid-of-a.txt", "b.txt": "oid-of-b.txt"])
    }

    private static let oid = String(repeating: "ab", count: 20)

    /// A host whose `ls-tree`, `ls-files` and `cat-file` answer as given; `rev-parse --verify` succeeds.
    private static func blobHost(tree: String = "", staged: String = "", verified: Bool = true, bytes: String = "file bytes\n") -> LeoFakeCommandRunner {
        LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            switch command.kind {
            case "version": return .ok(version)
            case "rev-parse": return .ok("/repo\n")
            case "ls-tree":
                guard verified else { return .ok(status: 128, stderr: "fatal: Not a valid object name zzzz\n") }
                return LeoCommandResult(status: 0, stdout: Data(tree.utf8), stderr: "")
            case "ls-files": return LeoCommandResult(status: 0, stdout: Data(staged.utf8), stderr: "")
            case "cat-file": return command.argv.last == oid ? .ok(bytes) : .ok(status: 128)
            default: return .ok()
            }
        }
    }

    @Test func blobOfAnAbsentPathIsNilBecauseTheListingIsEmpty() async throws {
        let workspace = Self.workspace(Self.blobHost())
        #expect(try await workspace.blob(rev: "HEAD", path: "gone.txt") == nil)
        #expect(try await workspace.indexBlob(path: "gone.txt") == nil)
    }

    @Test func aPresentBlobIsReadByTheOidTheListingNamed() async throws {
        let fake = Self.blobHost(tree: "100644 blob \(Self.oid)\tdir/a.txt\0", staged: "100755 \(Self.oid) 0\tdir/a.txt\0")
        let workspace = Self.workspace(fake)
        #expect(try await workspace.blob(rev: "HEAD", path: "dir/a.txt") == Data("file bytes\n".utf8))
        #expect(try await workspace.indexBlob(path: "dir/a.txt") == Data("file bytes\n".utf8))
        let reads = await fake.commands.filter { $0.kind == "cat-file" }.map(\.argv.last)
        #expect(reads == [Self.oid, Self.oid])
    }

    @Test func aTreeOrSubmoduleOrNeighbouringPathIsNotTheFile() async throws {
        let tree = Self.workspace(Self.blobHost(tree: "040000 tree \(Self.oid)\tdir\0"))
        #expect(try await tree.blob(rev: "HEAD", path: "dir") == nil)
        let submodule = Self.workspace(Self.blobHost(tree: "160000 commit \(Self.oid)\tsub\0", staged: "160000 \(Self.oid) 0\tsub\0"))
        #expect(try await submodule.blob(rev: "HEAD", path: "sub") == nil)
        #expect(try await submodule.indexBlob(path: "sub") == nil)
        let other = Self.workspace(Self.blobHost(tree: "100644 blob \(Self.oid)\tother.txt\0"))
        #expect(try await other.blob(rev: "HEAD", path: "a.txt") == nil)
    }

    @Test func aConflictedPathHasNoIndexVersion() async throws {
        let stages = (1...3).map { "100644 \(Self.oid) \($0)\tc.txt\0" }.joined()
        #expect(try await Self.workspace(Self.blobHost(staged: stages)).indexBlob(path: "c.txt") == nil)
    }

    @Test func blobOfAnUnknownRevisionThrowsInsteadOfReadingAsAbsent() async throws {
        let workspace = Self.workspace(Self.blobHost(verified: false))
        await #expect(throws: LeoGitError.failed(status: 128, stderr: "fatal: Not a valid object name zzzz\n")) {
            try await workspace.blob(rev: "zzzz", path: "a.txt")
        }
    }

    /// Over SSH every process is a round trip: an absent path costs one, a present file two.
    @Test func blobSpendsOneProcessWhenAbsentAndTwoWhenPresent() async throws {
        let absent = Self.blobHost()
        _ = try await Self.workspace(absent).blob(rev: "HEAD", path: "gone.txt")
        let present = Self.blobHost(tree: "100644 blob \(Self.oid)\ta.txt\0")
        _ = try await Self.workspace(present).blob(rev: "HEAD", path: "a.txt")
        func spent(_ fake: LeoFakeCommandRunner) async -> [String] {
            await fake.commands.filter { $0.kind != "version" && !$0.argv.contains("--show-toplevel") }.map(\.kind)
        }
        #expect(await spent(absent) == ["ls-tree"], "no separate verify: ls-tree fails on a bad revision itself")
        #expect(await spent(present) == ["ls-tree", "cat-file"])
    }

    /// Presence never depends on what git says on stderr, in any language.
    @Test(arguments: ["", "fatal: path 'x' does not exist in 'HEAD'", "Schwerwiegend: Pfad 'x' existiert nicht in 'HEAD'"])
    func aFailingListingThrowsWhateverItSays(stderr: String) async throws {
        let fake = LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            switch command.kind {
            case "version": return .ok(Self.version)
            case "rev-parse": return command.argv.contains("--verify") ? .ok() : .ok("/repo\n")
            default: return .ok(status: 128, stderr: stderr)
            }
        }
        let workspace = Self.workspace(fake)
        await #expect(throws: LeoGitError.failed(status: 128, stderr: stderr)) { try await workspace.blob(rev: "HEAD", path: "x") }
        await #expect(throws: LeoGitError.failed(status: 128, stderr: stderr)) { try await workspace.indexBlob(path: "x") }
    }

    @Test func commitsAreRequestedAsMergeBaseToHeadCappedAt500() async throws {
        let fake = Self.host()
        _ = try await Self.workspace(fake).commits(from: "abc123")
        let log = try #require(await fake.commands.last)
        #expect(log.argv.contains("abc123..HEAD"))
        #expect(log.argv.contains("--max-count=500"))
    }

    // MARK: Files and search

    @Test func listFilesInARepoUsesLsFilesFromTheRoot() async throws {
        let fake = Self.host(["ls-files": .ok("a.swift\u{0}b/c.swift\u{0}")])
        let list = try await Self.workspace(fake).listFiles()
        #expect(list.paths == ["a.swift", "b/c.swift"])
        #expect(!list.isTruncated)
        #expect(await fake.commands.last?.kind == "ls-files")
        #expect(await fake.commands.last?.directory == "/repo")
    }

    @Test func listFilesOutsideARepoUsesRipgrepInTheWorkspaceFolder() async throws {
        let fake = Self.host(["rev-parse": .ok(status: 128, stderr: "fatal: not a git repository"), "rg": .ok("x.txt\u{0}y.txt\u{0}")])
        let list = try await Self.workspace(fake, directory: "/work").listFiles()
        #expect(list.paths == ["x.txt", "y.txt"])
        let command = try #require(await fake.commands.last)
        #expect(command.argv == ["rg", "--files", "--hidden", "--glob=!.git", "-0"])
        #expect(command.directory == "/work")
    }

    @Test func listFilesIsCappedAndFlagged() async throws {
        let count = LeoGitWorkspace.fileLimit + 5
        let big = (0..<count).map { "f\($0)" }.joined(separator: "\u{0}")
        let fake = Self.host(["ls-files": .ok(big)])
        let list = try await Self.workspace(fake).listFiles()
        #expect(list.paths.count == LeoGitWorkspace.fileLimit)
        #expect(list.isTruncated)
    }

    @Test func missingRgFallsBackToGitGrepInRepo() async throws {
        let grep = "f.txt\u{0}3\u{0}6\u{0}some needle and needle here\n"
        let only = "f.txt\u{0}3\u{0}6\u{0}needle\nf.txt\u{0}3\u{0}99\u{0}needle\n"
        let fake = LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            switch command.kind {
            case "version": return .ok(Self.version)
            case "rev-parse": return .ok("/repo\n")
            case "rg": throw .toolMissing("rg")
            default: return .ok(command.argv.contains("-o") ? only : grep)
            }
        }
        let results = try await Self.workspace(fake, directory: "/repo/sub").search(LeoSearchQuery(pattern: "needle"))
        #expect(results.files.map(\.path) == ["f.txt"])
        #expect(results.files[0].matches[0].ranges == [5..<11], "the first match, from git's two runs, verified against the line")
        let greps = await fake.commands.filter { $0.kind == "grep" }
        #expect(greps.count == 2)
        #expect(greps.map { $0.argv.contains("-o") } == [false, true])
        #expect(greps.allSatisfy { $0.directory == "/repo/sub" }, "the fallback searches the workspace folder, not the whole repo")
    }

    @Test func missingRgOutsideARepoSaysSo() async throws {
        let fake = LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            switch command.kind {
            case "version": return .ok(Self.version)
            case "rev-parse": return .ok(status: 128, stderr: "fatal: not a git repository")
            default: throw .toolMissing("rg")
            }
        }
        await #expect(throws: LeoGitError.command(.toolMissing("rg"))) {
            try await Self.workspace(fake).search(LeoSearchQuery(pattern: "x"))
        }
    }

    @Test func ripgrepSearchParsesAndTreatsExit1AsNoMatches() async throws {
        let data = try LeoGitFixtures.data(LeoGitFixtures.versions(tool: "rg")[0], "search.fixed", tool: "rg")
        let hits = Self.host(["rg": LeoCommandResult(status: 0, stdout: data, stderr: "")])
        let results = try await Self.workspace(hits).search(LeoSearchQuery(pattern: "match"))
        #expect(results.files.contains { $0.path == "plain.txt" })
        #expect(!results.isTruncated)

        let none = Self.host(["rg": .ok(status: 1)])
        #expect(try await Self.workspace(none).search(LeoSearchQuery(pattern: "zzz")).files.isEmpty)
    }

    @Test func ripgrepErrorWithNoOutputIsAFailureWithItsMessage() async throws {
        let bad = Self.host(["rg": .ok(status: 2, stderr: "regex parse error: unclosed group")])
        await #expect(throws: LeoGitError.failed(status: 2, stderr: "regex parse error: unclosed group")) {
            try await Self.workspace(bad).search(LeoSearchQuery(pattern: "(", isRegex: true))
        }
    }

    @Test func searchResultsAreCappedAtTenThousandMatches() async throws {
        func file(_ index: Int, matches: Int) -> String {
            let path = #"{"text":"./f\#(index).txt"}"#
            var lines = [#"{"type":"begin","data":{"path":\#(path)}}"#]
            for line in 1...matches {
                lines.append(#"{"type":"match","data":{"path":\#(path),"lines":{"text":"x\n"},"line_number":\#(line),"absolute_offset":0,"submatches":[{"match":{"text":"x"},"start":0,"end":1}]}}"#)
            }
            lines.append(#"{"type":"end","data":{"path":\#(path),"binary_offset":null,"stats":{}}}"#)
            return lines.joined(separator: "\n") + "\n"
        }
        let output = (0..<3).map { file($0, matches: 4_000) }.joined()
        let fake = Self.host(["rg": .ok(output)])
        let results = try await Self.workspace(fake).search(LeoSearchQuery(pattern: "x"))
        #expect(results.files.map { $0.matches.count } == [4_000, 4_000, 2_000])
        #expect(results.isTruncated)
    }

    // MARK: Mutations

    @Test func twoStagesNeverOverlap() async throws {
        let firstGate = LeoTestGate()
        let fake = LeoFakeCommandRunner { command in
            switch command.kind {
            case "version": return .ok(Self.version)
            case "rev-parse": return .ok("/repo\n")
            case "apply":
                if command.stdin == Data("first".utf8) { await firstGate.wait() }
                return .ok()
            default: return .ok()
            }
        }
        let workspace = Self.workspace(fake)
        let first = Task { try await workspace.stage(patch: Data("first".utf8)) }
        // The first apply is now running (and parked on its gate).
        while await fake.commands.filter({ $0.kind == "apply" }).count < 1 { await Task.yield() }
        let second = Task { try await workspace.stage(patch: Data("second".utf8)) }
        // Give the second every chance to start; it must not while the first holds the lock.
        for _ in 0..<50 { await Task.yield() }
        #expect(await fake.commands.filter { $0.kind == "apply" }.count == 1)

        await firstGate.open()
        try await first.value
        try await second.value
        let applied = await fake.commands.filter { $0.kind == "apply" }.compactMap { $0.stdin }
        #expect(applied == [Data("first".utf8), Data("second".utf8)])
    }

    @Test func aFailedMutationReleasesTheLockForTheNext() async throws {
        let fake = Self.host(["apply": .ok(status: 1, stderr: "error: patch failed")])
        let workspace = Self.workspace(fake)
        await #expect(throws: LeoGitError.failed(status: 1, stderr: "error: patch failed")) { try await workspace.stage(patch: Data("p".utf8)) }
        await #expect(throws: LeoGitError.failed(status: 1, stderr: "error: patch failed")) { try await workspace.unstage(patch: Data("p".utf8)) }
    }

    @Test func lockedIndexRetriesOnceThenThrowsIndexLocked() async throws {
        let lock = "fatal: Unable to create '/repo/.git/index.lock': File exists."
        let fake = Self.host(["apply": .ok(status: 128, stderr: lock)])
        let sleepLog = LeoSleepLog()
        let workspace = Self.workspace(fake, sleepLog: sleepLog)
        await #expect(throws: LeoGitError.indexLocked) { try await workspace.stage(patch: Data("p".utf8)) }
        #expect(await fake.commands.filter { $0.kind == "apply" }.count == 2, "one try plus one retry")
        #expect(await sleepLog.durations == [LeoGitWorkspace.lockRetryDelay])
        #expect(LeoGitWorkspace.lockRetryDelay == .milliseconds(500))
    }

    @Test func lockedIndexThatClearsOnRetrySucceeds() async throws {
        let attempts = LeoCallCounter()
        let fake = LeoFakeCommandRunner { command in
            switch command.kind {
            case "version": return .ok(Self.version)
            case "rev-parse": return .ok("/repo\n")
            default:
                return await attempts.next() == 1 ? .ok(status: 128, stderr: "Unable to create '.git/index.lock'") : .ok()
            }
        }
        try await Self.workspace(fake).commit(message: "m")
    }

    @Test func unstageFileUsesRmCachedWhenHeadIsUnborn() async throws {
        let unborn = LeoFakeCommandRunner { command in
            switch command.kind {
            case "version": return .ok(Self.version)
            case "rev-parse" where command.argv.contains("--verify"): return .ok(status: 1)
            case "rev-parse": return .ok("/repo\n")
            default: return .ok()
            }
        }
        try await Self.workspace(unborn).unstageFile("first.txt")
        let command = try #require(await unborn.commands.last)
        #expect(command.kind == "rm")
        #expect(command.argv.suffix(3) == ["-q", "--", "first.txt"])

        let born = Self.host(["rev-parse": .ok("/repo\n")])
        try await Self.workspace(born).unstageFile("first.txt")
        #expect(await born.commands.last?.kind == "restore")
    }

    @Test func discardRestoresFromHeadAtTheRoot() async throws {
        let fake = Self.host()
        try await Self.workspace(fake).discard(path: "dir/f.txt")
        let command = try #require(await fake.commands.last)
        #expect(command.argv.contains("--source=HEAD"))
        #expect(command.argv.suffix(2) == ["--", "dir/f.txt"])
        #expect(command.directory == "/repo")
    }

    @Test func indexSignatureReadsWhatIsStagedNotTheWholeIndex() async throws {
        let fake = Self.host()
        _ = try await Self.workspace(fake).indexSignature()
        let commands = await fake.commands
        #expect(!commands.contains { $0.kind == "ls-files" }, "never the whole index: it is read on every poll")
        let diff = try #require(commands.first { $0.kind == "diff" })
        for flag in ["--cached", "--raw", "-z", "--no-renames", "--no-abbrev", "--no-optional-locks"] {
            #expect(diff.argv.contains(flag), "\(flag)")
        }
    }

    @Test func commitFailureCarriesTheHookOutputTail() async throws {
        let fake = Self.host(["commit": .ok("lint: 2 problems\n", status: 1, stderr: "pre-commit hook failed\n")])
        await #expect(throws: LeoGitError.commitFailed(status: 1, output: "lint: 2 problems\npre-commit hook failed")) {
            try await Self.workspace(fake).commit(message: "m")
        }
    }

    @Test func commitOutputTailKeepsTheLast200Lines() async throws {
        let lines = (1...250).map { "line \($0)" }.joined(separator: "\n") + "\n"
        let fake = Self.host(["commit": .ok(lines, status: 1, stderr: "")])
        do {
            try await Self.workspace(fake).commit(message: "m")
            Issue.record("the commit should fail")
        } catch {
            guard case .commitFailed(_, let output) = error else {
                Issue.record("unexpected \(error)")
                return
            }
            let kept = output.split(separator: "\n").map(String.init)
            #expect(kept.count == LeoGitWorkspace.commitOutputTailLines)
            #expect(kept.first == "line 51")
            #expect(kept.last == "line 250")
        }
    }

    @Test func commitStillReportsALockedIndexAsBusy() async throws {
        let fake = Self.host(["commit": .ok(status: 128, stderr: "fatal: Unable to create '/repo/.git/index.lock': File exists.")])
        await #expect(throws: LeoGitError.indexLocked) { try await Self.workspace(fake).commit(message: "m") }
    }

    @Test func stageFilesAddsEveryPathInOneCommand() async throws {
        let fake = Self.host()
        try await Self.workspace(fake).stageFiles(["old name.txt", "new name.txt"])
        let adds = await fake.commands.filter { $0.kind == "add" }
        #expect(adds.count == 1)
        #expect(adds.first?.argv.suffix(3) == ["--", "old name.txt", "new name.txt"])
    }

    @Test func unstageFilesRestoresEveryPathInOneCommand() async throws {
        let fake = Self.host()
        try await Self.workspace(fake).unstageFiles(["a.txt", "b.txt"])
        let restores = await fake.commands.filter { $0.kind == "restore" }
        #expect(restores.count == 1)
        #expect(restores.first?.argv.suffix(3) == ["--", "a.txt", "b.txt"])
    }

    @Test func stageFilesRefusesALossyName() async throws {
        let fake = Self.host()
        await #expect(throws: LeoGitError.unaddressablePath("bad\u{FFFD}.txt")) {
            try await Self.workspace(fake).stageFiles(["ok.txt", "bad\u{FFFD}.txt"])
        }
        #expect(await fake.commands.filter { $0.kind == "add" }.isEmpty)
    }

    @Test func commitSendsTheMessageOnStdin() async throws {
        let fake = Self.host()
        try await Self.workspace(fake).commit(message: "#123 fix")
        #expect(await fake.commands.last?.stdin == Data("#123 fix".utf8))
    }

    // MARK: Non-UTF-8 names

    @Test func listFilesFlagsNamesThatAreNotUTF8() async throws {
        var listing = Data("ok.txt".utf8)
        listing.append(0)
        listing.append(contentsOf: Array("v".utf8) + [0xFF])
        listing.append(0)
        let fake = LeoFakeCommandRunner { (command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            switch command.kind {
            case "version": return .ok(Self.version)
            case "rev-parse": return .ok("/repo\n")
            case "ls-files": return LeoCommandResult(status: 0, stdout: listing, stderr: "")
            default: return .ok()
            }
        }
        let list = try await Self.workspace(fake).listFiles()
        #expect(list.lossyPaths == ["v\u{FFFD}"])
        #expect(list.paths.contains("ok.txt"))
    }

    @Test(arguments: ["victim\u{FFFD}.txt", "dir/v\u{FFFD}"])
    func mutatingAPathThatCannotBeAddressedExactlyIsRefusedBeforeGitRuns(path: String) async throws {
        let fake = Self.host()
        let workspace = Self.workspace(fake)
        await #expect(throws: LeoGitError.unaddressablePath(path)) { try await workspace.discard(path: path) }
        await #expect(throws: LeoGitError.unaddressablePath(path)) { try await workspace.stageFile(path) }
        await #expect(throws: LeoGitError.unaddressablePath(path)) { try await workspace.unstageFile(path) }
        #expect(await fake.commands.isEmpty, "no git process may start for a lossy path")
    }

    @Test func aPatchWhoseHeaderNamesAnUnaddressableFileIsRefused() async throws {
        let patch = Data("diff --git a/v\u{FFFD}.txt b/v\u{FFFD}.txt\n--- a/v\u{FFFD}.txt\n+++ b/v\u{FFFD}.txt\n@@ -1 +1 @@\n-a\n+b\n".utf8)
        let fake = Self.host()
        let workspace = Self.workspace(fake)
        // The error names the offending header line.
        let header = "diff --git a/v\u{FFFD}.txt b/v\u{FFFD}.txt"
        await #expect(throws: LeoGitError.unaddressablePath(header)) { try await workspace.stage(patch: patch) }
        await #expect(throws: LeoGitError.unaddressablePath(header)) { try await workspace.unstage(patch: patch) }
        #expect(await fake.commands.isEmpty)
    }

    /// git C-quotes header paths with `core.quotepath` on: a path holding U+FFFD arrives as
    /// `"v\357\277\275.txt"`, which `git apply` resolves to the real `v\u{FFFD}.txt`.
    private static func quotedPatch(_ path: String, header: String = "diff --git") -> Data {
        let prefix = header == "diff --git" ? "diff --git \"a/\(path)\" \"b/\(path)\"\n" : "\(header) \"\(path)\"\n"
        return Data("\(prefix)--- \"a/\(path)\"\n+++ \"b/\(path)\"\n@@ -1 +1 @@\n-a\n+b\n".utf8)
    }

    @Test(arguments: [#"v\357\277\275.txt"#, #"dir/\357\277\275"#, #"bad\377.txt"#])
    func aQuotedHeaderPathThatIsLossyIsRefused(escaped: String) async throws {
        let fake = Self.host()
        let workspace = Self.workspace(fake)
        let patch = Self.quotedPatch(escaped)
        await #expect(throws: LeoGitError.self) { try await workspace.stage(patch: patch) }
        await #expect(throws: LeoGitError.self) { try await workspace.unstage(patch: patch) }
        #expect(await fake.commands.isEmpty, "no git process may start for a lossy path, quoted or not")
    }

    @Test(arguments: ["rename from", "rename to", "copy from", "copy to"])
    func aQuotedRenameOrCopyHeaderIsCheckedToo(header: String) async throws {
        let fake = Self.host()
        let patch = Data("diff --git a/x b/y\n\(header) \"v\\357\\277\\275.txt\"\n".utf8)
        await #expect(throws: LeoGitError.self) { try await Self.workspace(fake).stage(patch: patch) }
        #expect(await fake.commands.isEmpty)
    }

    @Test(arguments: [#"caf\303\251.txt"#, #"we\"ird.txt"#, #"tab\there.txt"#, #"back\\slash.txt"#, #"new\nline.txt"#])
    func aQuotedHeaderPathThatIsValidTextStillWorks(escaped: String) async throws {
        let fake = Self.host()
        try await Self.workspace(fake).stage(patch: Self.quotedPatch(escaped))
        #expect(await fake.commands.last?.kind == "apply")
    }

    @Test func aMalformedQuotedHeaderIsRefusedRatherThanGuessed() async throws {
        let fake = Self.host()
        let patch = Data("diff --git \"a/unterminated b/x\n--- \"a/x\n+++ b/x\n".utf8)
        await #expect(throws: LeoGitError.self) { try await Self.workspace(fake).stage(patch: patch) }
        #expect(await fake.commands.isEmpty)
    }

    @Test func aReplacementCharacterInsideAHunkBodyIsNotAPathAndIsAllowed() async throws {
        let patch = Data("diff --git a/f.txt b/f.txt\n--- a/f.txt\n+++ b/f.txt\n@@ -1 +1 @@\n-old\u{FFFD}\n+new\u{FFFD}\n".utf8)
        let fake = Self.host()
        try await Self.workspace(fake).stage(patch: patch)
        #expect(await fake.commands.last?.kind == "apply")
    }
}

actor LeoCallCounter {
    private var value = 0
    func next() -> Int { value += 1; return value }
}
