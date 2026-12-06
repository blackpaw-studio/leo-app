#if os(macOS)
import Foundation
import Testing

@testable import LeoKit

/// Scope loading against a real throwaway repository and the real git CLI.
@Suite(.enabled(if: LeoTestProcessRunner.gitIsInstalled))
struct LeoChangesIntegrationTests {
    typealias Repo = LeoGitWorkspaceIntegrationTests.Repo

    /// The repo's workspace, wired to the local filesystem for untracked reads and removal.
    static func workspace(_ repo: Repo) -> LeoGitWorkspace {
        LeoGitWorkspace(
            runner: repo.runner, directory: repo.root.path, versionCache: LeoGitVersionCache(),
            files: LeoFileAccessor.local(), sleep: { _ in })
    }

    static func lines(_ count: Int, edits: [Int: String] = [:]) -> String {
        (1...count).map { (edits[$0] ?? "line \($0)") + "\n" }.joined()
    }

    /// main has a.txt, b.txt, c.txt; `feature` edits a.txt in a commit.
    static func featureRepo() async throws -> Repo {
        let repo = try await Repo.make()
        for name in ["a.txt", "b.txt", "c.txt"] { try repo.write(name, Self.lines(20)) }
        try await repo.commitAll("base")
        try await repo.git("checkout", "-q", "-b", "feature")
        try repo.write("a.txt", lines(20, edits: [3: "committed edit"]))
        try await repo.commitAll("feature work")
        return repo
    }

    /// What the poll compares: git's own blob id of each file's bytes, so a second edit that keeps
    /// the line counts (and so `git status`) the same still shows as a different id.
    @Test func worktreeOIDsAreGitsBlobIdsAndSeeASameLengthSecondEdit() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("b.txt", Self.lines(20, edits: [10: "first edit"]))
        try repo.write("-rf", "hostile\n")
        try repo.write("with space.txt", "spaced\n")
        let workspace = Self.workspace(repo)
        let paths = ["b.txt", "-rf", "with space.txt"]

        let before = try await workspace.worktreeOIDs(of: paths)
        for path in paths {
            let expected = try await repo.git("hash-object", "--no-filters", "--", path).trimmingCharacters(in: .newlines)
            #expect(before[path] == expected, "\(path)")
        }
        try repo.write("b.txt", Self.lines(20, edits: [10: "other edit"]))  // same length as the first
        let after = try await workspace.worktreeOIDs(of: paths)

        #expect(after["b.txt"] != before["b.txt"])
        #expect(after["-rf"] == before["-rf"])
    }

    @Test func worktreeOIDsLeaveOutAFileThatIsGone() async throws {
        let repo = try await Self.featureRepo()
        try FileManager.default.removeItem(at: repo.root.appendingPathComponent("c.txt"))
        let oids = try await Self.workspace(repo).worktreeOIDs(of: ["a.txt", "c.txt"])
        #expect(Set(oids.keys) == ["a.txt"])
    }

    @Test func allChangesMatchesGitDiffMergeBase() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("b.txt", Self.lines(20, edits: [10: "uncommitted edit"]))
        try FileManager.default.removeItem(at: repo.root.appendingPathComponent("c.txt"))
        try repo.write("d.txt", "staged new\n")
        try await repo.git("add", "d.txt")

        let set = try await Self.workspace(repo).changes(in: .allChanges)

        let mergeBase = try await repo.git("merge-base", "HEAD", "main").trimmingCharacters(in: .newlines)
        let raw = try await repo.git("diff", "-M", "--no-ext-diff", "-U3", mergeBase, "--")
        let expected = try LeoUnifiedDiffParser.parse(Data(raw.utf8)).sorted { $0.path < $1.path }
        let actual = set.files.map(\.diff).sorted { $0.path < $1.path }
        #expect(set.mergeBase == mergeBase && set.fallback == nil)
        #expect(actual.map(\.path) == ["a.txt", "b.txt", "c.txt", "d.txt"])
        #expect(actual == expected)
        #expect(set.files.allSatisfy { $0.state == .loaded })
        let numstat = try await repo.workspace.numstat(from: mergeBase)
        #expect(set.totals == LeoChangeTotals(
            fileCount: 4, additions: numstat.reduce(0) { $0 + ($1.added ?? 0) },
            deletions: numstat.reduce(0) { $0 + ($1.deleted ?? 0) }))
    }

    /// The synthesized untracked diff must be what git itself says once the file is intent-to-add.
    @Test(arguments: [LeoDiffScope.allChanges, .uncommitted])
    func untrackedDiffsMatchWhatGitShowsAfterAddIntent(scope: LeoDiffScope) async throws {
        let repo = try await Self.featureRepo()
        try FileManager.default.createDirectory(at: repo.root.appendingPathComponent("notes"), withIntermediateDirectories: true)
        try repo.write("notes/new.txt", Self.lines(30))
        try repo.write("run.sh", "#!/bin/sh\necho hi\n")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: repo.root.appendingPathComponent("run.sh").path)
        try repo.write("no-newline.txt", "last line has no newline")
        try repo.write("crlf.txt", "one\r\ntwo\r\n")
        try repo.write("empty.txt", "")
        try FileManager.default.createSymbolicLink(
            atPath: repo.root.appendingPathComponent("link").path, withDestinationPath: "notes/new.txt")
        let paths = ["notes/new.txt", "run.sh", "no-newline.txt", "crlf.txt", "empty.txt", "link"]

        let set = try await Self.workspace(repo).changes(in: scope)
        let synthesized = Dictionary(uniqueKeysWithValues: set.files.map { ($0.path, $0.diff) })
        try await repo.git("add", "-N", "--", paths[0], paths[1], paths[2], paths[3], paths[4], paths[5])

        for path in paths {
            let mine = try #require(synthesized[path], "\(path) is in the review")
            let git = try #require(try await repo.workspace.diff(from: "HEAD", paths: [path]).first, "\(path)")
            #expect(mine.status == .added && git.status == .added, "\(path)")
            #expect(mine.newMode == git.newMode && mine.newMode != nil, "\(path) mode")
            #expect(mine.hunks == git.hunks, "\(path) hunk headers and lines")
            #expect(mine.isBinary == git.isBinary && mine.isValidUTF8 == git.isValidUTF8, "\(path)")
        }
        #expect(synthesized["run.sh"]?.newMode == "100755" && synthesized["link"]?.newMode == "120000")
        #expect(synthesized["notes/new.txt"]?.hunks.first?.newCount == 30)
    }

    @Test(arguments: [LeoDiffScope.allChanges, .uncommitted])
    func anUntrackedSymlinkShowsItsLinkTextNeverTheTarget(scope: LeoDiffScope) async throws {
        let repo = try await Self.featureRepo()
        let outside = repo.temp.url.appendingPathComponent("credentials")
        try "aws_secret=hunter2\n".write(to: outside, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            atPath: repo.root.appendingPathComponent("creds").path, withDestinationPath: outside.path)

        let set = try await Self.workspace(repo).changes(in: scope)

        let file = try #require(set.files.first { $0.path == "creds" })
        #expect(file.diff.newMode == "120000" && file.diff.status == .added && file.state == .loaded)
        let text = file.diff.hunks.flatMap(\.lines).map(\.text)
        #expect(text.first == outside.path, "the link text")
        #expect(!text.contains { $0.contains("hunter2") }, "the target's contents never reach the review")
    }

    @Test func anUntrackedExecutableKeepsItsExecBit() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("run.sh", "#!/bin/sh\necho hi\n")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: repo.root.appendingPathComponent("run.sh").path)
        try repo.write("plain.txt", "plain\n")

        let set = try await Self.workspace(repo).changes(in: .uncommitted)

        #expect(set.files.first { $0.path == "run.sh" }?.diff.newMode == "100755")
        #expect(set.files.first { $0.path == "plain.txt" }?.diff.newMode == "100644")
    }

    /// git never lists a FIFO as untracked, and the review must not wait on one either.
    @Test func aFifoInTheWorkspaceNeitherHangsNorAppears() async throws {
        let repo = try await Self.featureRepo()
        #expect(mkfifo(repo.root.appendingPathComponent("pipe").path, 0o600) == 0)
        try repo.write("beside.txt", "x\n")

        let set = try await Self.workspace(repo).changes(in: .uncommitted)

        #expect(set.files.map(\.path) == ["beside.txt"])
    }

    @Test func anUncommittedRenameKeepsTheBranchsCommittedLinesCommitted() async throws {
        let repo = try await Self.featureRepo()  // a.txt carries a committed edit on line 3
        try await repo.git("mv", "a.txt", "moved.txt")
        try repo.write("moved.txt", Self.lines(20, edits: [3: "committed edit", 15: "uncommitted edit"]))
        let workspace = Self.workspace(repo)

        let set = try await workspace.changes(in: .allChanges)
        let file = try #require(set.files.first { $0.path == "moved.txt" })
        #expect(file.diff.oldPath == "a.txt")
        let versions = await workspace.versions(of: file.path, oldPath: file.diff.oldPath, in: set)

        let head = try #require(try await versions.head().text)
        #expect(head == Self.lines(20, edits: [3: "committed edit"]), "HEAD's version, read at the pre-rename name")
        let worktree = try repo.read("moved.txt")
        let base = try #require(try await versions.mergeBase().text)
        let origins = try file.diff.hunks.map {
            try LeoHunkClassifier.origin(hunk: $0, mergeBase: base, head: head, worktree: worktree)
        }
        #expect(origins == [.committed, .uncommitted], "the branch's line-3 edit is not mislabelled uncommitted")
    }

    /// git translates its messages when the host's locale asks for it (Homebrew and most Linux
    /// builds ship the catalogs), so presence must never be read from stderr text.
    private static let german = ["LANGUAGE": "de", "LC_ALL": "de_DE.UTF-8"]

    /// Whether the test machine's git really speaks German (a gettext build with the catalogs;
    /// Apple's /usr/bin/git has none). Where it doesn't, the German cases would pass without
    /// testing anything, so they aren't run.
    static let gitTranslatesToGerman: Bool = {
        guard let git = LeoTestProcessRunner.executable(named: "git") else { return false }
        let process = Process()
        process.executableURL = git
        process.arguments = ["show", "no-such-ref"]
        process.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory())
        process.environment = german.merging(["GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]) { $1 }
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        let text = String(bytes: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        return !text.isEmpty && !text.hasPrefix("fatal:")
    }()

    /// `false` always; `true` too only where git translates.
    static let languages: [Bool] = gitTranslatesToGerman ? [false, true] : [false]

    /// Makes the repo's git speak German, and requires that it really does.
    private static func speakGerman(_ repo: Repo) async throws {
        repo.runner.overrides.set(german)
        let failure = try await repo.runner.run(
            LeoCommand(argv: ["git", "show", "no-such-ref"], directory: repo.root.path, stdin: nil, timeout: LeoCommandTimeout.read, outputLimit: LeoCommandOutputLimit.small))
        try #require(!failure.stderr.isEmpty && !failure.stderr.hasPrefix("fatal:"), "git must really translate its errors, or this case proves nothing")
    }

    @Test(arguments: languages)
    func blobsAreNilOnlyWhenTheFileIsReallyAbsent(german: Bool) async throws {
        let repo = try await Self.featureRepo()  // a.txt edited on the branch; nothing added yet
        try repo.write("fresh.txt", "untracked\n")
        try repo.write("added.txt", "added on the branch\n")
        try await repo.commitAll("add a file")
        if german { try await Self.speakGerman(repo) }
        let workspace = Self.workspace(repo)
        let mergeBase = try await repo.git("merge-base", "HEAD", "main").trimmingCharacters(in: .newlines)

        #expect(try await workspace.blob(rev: "HEAD", path: "nope.txt") == nil)
        #expect(try await workspace.blob(rev: mergeBase, path: "added.txt") == nil, "an added file has no base version")
        #expect(try await workspace.blob(rev: "HEAD", path: "added.txt") == Data("added on the branch\n".utf8))
        #expect(try await workspace.indexBlob(path: "nope.txt") == nil)
        #expect(try await workspace.blob(rev: mergeBase, path: "a.txt") == Data(Self.lines(20).utf8))
        await #expect(throws: LeoGitError.self) { try await workspace.blob(rev: "no-such-ref", path: "a.txt") }
        await #expect(throws: LeoGitError.self) { try await workspace.blob(rev: "HEAD~99", path: "a.txt") }
    }

    @Test(arguments: languages)
    func anAddedOrRenamedFileHasNoBaseVersionToThrowOver(german: Bool) async throws {
        let repo = try await Self.featureRepo()
        try repo.write("added.txt", "new\n")
        try await repo.git("mv", "b.txt", "renamed.txt")
        try await repo.git("add", "added.txt")
        if german { try await Self.speakGerman(repo) }
        let workspace = Self.workspace(repo)

        let set = try await workspace.changes(in: .allChanges)

        let added = await workspace.versions(of: "added.txt", in: set)
        #expect(try await added.mergeBase() == .absent)
        #expect(try await added.head() == .absent)
        #expect(try await added.index() == .text("new\n"))
        let renamed = try #require(set.files.first { $0.path == "renamed.txt" })
        let versions = await workspace.versions(of: "renamed.txt", oldPath: renamed.diff.oldPath, in: set)
        #expect(try await versions.mergeBase() == .text(Self.lines(20)))
        #expect(try await versions.head() == .text(Self.lines(20)), "an uncommitted rename: HEAD at the old path")
    }

    /// Mid-merge a conflicted path exists only at stages 1-3: it has no index version to show.
    @Test(arguments: languages)
    func aConflictedFilesIndexVersionIsAbsent(german: Bool) async throws {
        let repo = try await Repo.make()
        try repo.write("c.txt", Self.lines(10))
        try await repo.commitAll("base")
        try await repo.git("checkout", "-q", "-b", "other")
        try repo.write("c.txt", Self.lines(10, edits: [5: "theirs"]))
        try await repo.commitAll("theirs")
        try await repo.git("checkout", "-q", "main")
        try repo.write("c.txt", Self.lines(10, edits: [5: "ours"]))
        try await repo.commitAll("ours")
        let merge = try await repo.runner.run(
            LeoCommand(argv: ["git", "merge", "other"], directory: repo.root.path, stdin: nil, timeout: LeoCommandTimeout.read, outputLimit: LeoCommandOutputLimit.diff))
        #expect(merge.status == 1, "the merge stops on the conflict")
        if german { try await Self.speakGerman(repo) }
        let workspace = Self.workspace(repo)

        #expect(try await workspace.indexBlob(path: "c.txt") == nil, "no stage-0 entry")
        #expect(try await workspace.blob(rev: "HEAD", path: "c.txt") == Data(Self.lines(10, edits: [5: "ours"]).utf8))
    }

    @Test func aRootCommitHasNoParentVersionAndAnUnbornRepoNoHeadVersion() async throws {
        let repo = try await Repo.make()
        let workspace = Self.workspace(repo)
        try repo.write("first.txt", "one\n")
        try await workspace.stageFile("first.txt")

        let unborn = try await workspace.changeList(in: .uncommitted)
        let staged = await workspace.versions(of: "first.txt", in: unborn)
        #expect(try await staged.head() == .absent && unborn.head == .unborn)
        #expect(try await staged.mergeBase() == .absent)
        #expect(try await staged.index() == .text("one\n"))

        try await workspace.commit(message: "root")
        let root = try await repo.git("rev-parse", "HEAD").trimmingCharacters(in: .newlines)
        let set = try await workspace.changeList(in: .commit(root))
        let versions = await workspace.versions(of: "first.txt", in: set)
        #expect(try await versions.mergeBase() == .absent, "the root commit has no parent")
        #expect(try await versions.head() == .text("one\n"))
    }

    @Test func aRepoWithNoBaseBranchShowsUncommittedAndSaysSo() async throws {
        let repo = try await Repo.make(initialBranch: "trunk")
        try repo.write("a.txt", Self.lines(5))
        try await repo.commitAll("base")
        try repo.write("a.txt", Self.lines(5, edits: [2: "edited"]))

        let set = try await Self.workspace(repo).changes(in: .allChanges)

        #expect(set.fallback == .noBaseBranch && set.base == nil)
        #expect(set.files.map(\.path) == ["a.txt"])
    }

    @Test func aDanglingOriginHeadIsNotTheBase() async throws {
        let repo = try await Self.featureRepo()
        try await repo.git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/gone")

        let set = try await Self.workspace(repo).changeList(in: .allChanges)

        #expect(set.base == "main" && set.fallback == nil, "falls through to the local main")
    }

    // MARK: Review actions against the real index

    /// One full-hunk stage patch for each hunk, as the review's Stage button builds it.
    private static func stagePatch(_ file: LeoFileDiff, hunk index: Int) throws -> Data {
        try #require(LeoPatchBuilder.stagePatch(
            indexToWorktree: file, within: LeoPatchBuilder.changedRange(of: file.hunks[index], side: .new)))
    }

    private static func parsed(_ diff: String) throws -> [LeoFileDiff] { try LeoUnifiedDiffParser.parse(Data(diff.utf8)) }

    @Test func stageOneOfThreeLeavesOnlyItInCached() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", Self.lines(40))
        try await repo.commitAll("base")
        let edited = Self.lines(40, edits: [2: "edit A", 20: "edit B", 38: "edit C"])
        try repo.write("f.txt", edited)
        let workspace = Self.workspace(repo)
        let file = try #require(try await workspace.diff(from: nil, paths: ["f.txt"]).first)
        #expect(file.hunks.count == 3)

        try await workspace.stage(patch: try Self.stagePatch(file, hunk: 1))

        let cached = try #require(try Self.parsed(try await repo.git("diff", "--cached")).first)
        #expect(cached.hunks.count == 1)
        let changed = cached.hunks.flatMap(\.lines).filter { $0.kind == .added || $0.kind == .removed }
        #expect(changed.map(\.text) == ["line 20", "edit B"], "only the middle edit is in the index")
        let unstaged = try #require(try Self.parsed(try await repo.git("diff")).first)
        #expect(unstaged.hunks.count == 2, "A and C are still unstaged")
        #expect(try repo.read("f.txt") == edited, "the working tree is untouched")

        // And the same hunk comes back out: Unstage builds from HEAD and the index blobs.
        let head = try #require(try await workspace.blob(rev: "HEAD", path: "f.txt").flatMap { String(data: $0, encoding: .utf8) })
        let index = try #require(try await workspace.indexBlob(path: "f.txt").flatMap { String(data: $0, encoding: .utf8) })
        let unstage = try #require(LeoPatchBuilder.unstagePatch(
            path: "f.txt", head: head, index: index, within: LeoPatchBuilder.changedRange(of: cached.hunks[0], side: .old)))
        try await workspace.unstage(patch: unstage)
        #expect(try await repo.git("diff", "--cached").isEmpty)
        #expect(try repo.read("f.txt") == edited)
    }

    @Test func stagingUntrackedFilesFromTheReviewKeepsTheirModesAndNeverStagesASymlinkTarget() async throws {
        let repo = try await Self.featureRepo()
        let secret = repo.temp.url.appendingPathComponent("credentials")
        try "aws_secret=hunter2\n".write(to: secret, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: repo.root.appendingPathComponent("notes"), withIntermediateDirectories: true)
        try repo.write("notes/new.txt", Self.lines(5))
        try repo.write("run.sh", "#!/bin/sh\necho hi\n")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: repo.root.appendingPathComponent("run.sh").path)
        try FileManager.default.createSymbolicLink(
            atPath: repo.root.appendingPathComponent("creds").path, withDestinationPath: secret.path)
        let workspace = Self.workspace(repo)
        let set = try await workspace.changes(in: .uncommitted)

        for path in ["notes/new.txt", "run.sh", "creds"] {
            let file = try #require(set.files.first { $0.path == path }?.diff, "\(path)")
            try await workspace.stage(patch: try Self.stagePatch(file, hunk: 0))
        }

        let entries = try await repo.git("ls-files", "-s", "--", "notes/new.txt", "run.sh", "creds")
        #expect(entries.contains("100644") && entries.contains("100755") && entries.contains("120000"))
        func mode(of path: String) async throws -> String {
            try await repo.git("ls-files", "-s", "--", path).split(separator: " ").first.map(String.init) ?? ""
        }
        #expect(try await mode(of: "notes/new.txt") == "100644")
        #expect(try await mode(of: "run.sh") == "100755")
        #expect(try await mode(of: "creds") == "120000", "staged as a symlink, not a regular file")
        #expect(try await repo.git("show", ":creds") == secret.path, "the index holds the link text")
        #expect(!(try await repo.git("show", ":creds")).contains("hunter2"))
        #expect(try await repo.git("show", ":notes/new.txt") == Self.lines(5))
        let status = try await workspace.status()
        #expect(status.entries.filter { $0.index == "A" }.map(\.path).sorted() == ["creds", "notes/new.txt", "run.sh"])
        #expect(try await workspace.status().entries.allSatisfy { $0.worktree == "." })
    }

    @Test func originChipsMatchGitBlame() async throws {
        let repo = try await Self.featureRepo()  // a.txt: line 3 edited in a branch commit
        try repo.write("a.txt", Self.lines(20, edits: [3: "committed edit", 15: "uncommitted edit"]))
        let workspace = Self.workspace(repo)
        let set = try await workspace.changes(in: .allChanges)
        let file = try #require(set.files.first { $0.path == "a.txt" })
        let versions = await workspace.versions(of: "a.txt", in: set)
        let base = try #require(try await versions.mergeBase().text)
        let head = try #require(try await versions.head().text)
        let worktree = try repo.read("a.txt")
        #expect(file.diff.hunks.count == 2)

        for hunk in file.diff.hunks {
            let origin = try LeoHunkClassifier.origin(hunk: hunk, mergeBase: base, head: head, worktree: worktree)
            let range = LeoPatchBuilder.changedRange(of: hunk, side: .new)
            // Blame of the working tree: a line git calls "Not Committed Yet" has an all-zero id.
            let porcelain = try await repo.git("blame", "--porcelain", "-L", "\(range.lowerBound),\(range.upperBound - 1)", "--", "a.txt")
            let ids = porcelain.split(separator: "\n").compactMap { line -> String? in
                let parts = line.split(separator: " ")
                guard parts.count >= 3, parts[0].count == 40, parts[0].allSatisfy(\.isHexDigit), Int(parts[1]) != nil else { return nil }
                return String(parts[0])
            }
            let zero = String(repeating: "0", count: 40)
            switch origin {
            case .committed:
                #expect(!ids.isEmpty && ids.allSatisfy { $0 != zero }, "blame says the lines are committed")
                let lines = try #require(try LeoHunkClassifier.headRange(of: hunk, head: head, worktree: worktree))
                #expect(try await workspace.newestCommit(path: "a.txt", lines: lines) == ids.first)
            case .uncommitted:
                #expect(!ids.isEmpty && ids.allSatisfy { $0 == zero }, "blame says Not Committed Yet")
            case .mixed:
                Issue.record("unexpected mixed hunk")
            }
        }
        let origins = try file.diff.hunks.map { try LeoHunkClassifier.origin(hunk: $0, mergeBase: base, head: head, worktree: worktree) }
        #expect(origins == [.committed, .uncommitted])
    }

    @Test func commitLeavesOnlyRemainder() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("a.txt", Self.lines(20, edits: [3: "committed edit", 15: "staged edit"]))
        try repo.write("b.txt", Self.lines(20, edits: [10: "left over"]))
        let workspace = Self.workspace(repo)
        #expect(try await workspace.changes(in: .uncommitted).files.map(\.path).sorted() == ["a.txt", "b.txt"])

        try await workspace.stageFile("a.txt")
        try await workspace.commit(message: "Commit a")

        let remainder = try await workspace.changes(in: .uncommitted)
        #expect(remainder.files.map(\.path) == ["b.txt"])
        let subject = try await repo.git("log", "-1", "--format=%s").trimmingCharacters(in: .newlines)
        #expect(subject == "Commit a")
        let head = try await repo.git("rev-parse", "HEAD").trimmingCharacters(in: .newlines)
        let commitScope = try await workspace.changes(in: .commit(head))
        #expect(commitScope.files.map(\.path) == ["a.txt"])
    }

    @Test func aFailingPreCommitHookReportsItsOutputAndCommitsNothing() async throws {
        let repo = try await Self.featureRepo()
        let hook = repo.root.appendingPathComponent(".git/hooks/pre-commit")
        try "#!/bin/sh\necho 'lint: trailing space in a.txt'\necho 'blocked by policy' >&2\nexit 1\n".write(to: hook, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        try repo.write("a.txt", Self.lines(20, edits: [3: "committed edit", 15: "staged edit"]))
        let workspace = Self.workspace(repo)
        let before = try await repo.git("rev-parse", "HEAD")

        try await workspace.stageFiles(["a.txt"])
        do {
            try await workspace.commit(message: "Blocked")
            Issue.record("the hook should have refused the commit")
        } catch {
            guard case .commitFailed(let status, let output) = error else {
                Issue.record("unexpected \(error)")
                return
            }
            #expect(status != 0)
            #expect(output.contains("lint: trailing space in a.txt"))
            #expect(output.contains("blocked by policy"))
        }
        #expect(try await repo.git("rev-parse", "HEAD") == before, "nothing was committed")
        #expect(try await repo.git("diff", "--cached", "--name-only").trimmingCharacters(in: .newlines) == "a.txt", "the index is kept")
    }

    @Test func discardTrackedAndUntracked() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("b.txt", Self.lines(20, edits: [10: "to discard"]))
        try FileManager.default.createDirectory(at: repo.root.appendingPathComponent("notes"), withIntermediateDirectories: true)
        try repo.write("notes/new.txt", "scratch\n")
        let workspace = Self.workspace(repo)

        try await workspace.discard(path: "b.txt")
        try await workspace.discard(path: "notes/new.txt")

        #expect(try repo.read("b.txt") == Self.lines(20))
        #expect(!FileManager.default.fileExists(atPath: repo.root.appendingPathComponent("notes/new.txt").path))
        #expect(try await workspace.status().entries.isEmpty)
    }

    @Test(arguments: [false, true])
    func discardingAStagedRenameRestoresTheOriginalName(edited: Bool) async throws {
        let repo = try await Self.featureRepo()
        let original = try repo.read("b.txt")
        try await repo.git("mv", "b.txt", "renamed.txt")
        if edited { try repo.write("renamed.txt", Self.lines(20, edits: [4: "edited after the move"])) }
        let workspace = Self.workspace(repo)
        let file = try #require(try await workspace.changes(in: .uncommitted).files.first { $0.path == "renamed.txt" })
        #expect(file.diff.oldPath == "b.txt" && file.diff.status == .renamed)

        try await workspace.discard(path: file.path, oldPath: file.diff.oldPath)

        #expect(try repo.read("b.txt") == original)
        #expect(!FileManager.default.fileExists(atPath: repo.root.appendingPathComponent("renamed.txt").path))
        #expect(try await workspace.status().entries.isEmpty, "no deleted-old-name left staged")
    }

    @Test func discardRefusesAnUntrackedSymlinkAndKeepsBothTheLinkAndItsTarget() async throws {
        let repo = try await Self.featureRepo()
        let outside = repo.temp.url.appendingPathComponent("outside.txt")
        try "precious".write(to: outside, atomically: true, encoding: .utf8)
        let link = repo.root.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: outside.path)
        let workspace = Self.workspace(repo)

        var refusal: LeoGitError?
        do { try await workspace.discard(path: "link.txt") } catch { refusal = error }

        guard case .failed(_, let stderr)? = refusal else {
            Issue.record("the refusal must be reported, got \(String(describing: refusal))")
            return
        }
        #expect(!stderr.isEmpty)
        #expect(try String(contentsOf: outside, encoding: .utf8) == "precious")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == outside.path, "the link itself survives")
        #expect(try repo.read("a.txt") == Self.lines(20, edits: [3: "committed edit"]), "tracked files are untouched")
    }

    @Test func discardRefusesAnUntrackedDirectoryEntryPointedAtByAFolderSymlink() async throws {
        let repo = try await Self.featureRepo()
        let outside = repo.temp.url.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try "keep".write(to: outside.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            atPath: repo.root.appendingPathComponent("folder").path, withDestinationPath: outside.path)

        await #expect(throws: LeoGitError.self) { try await Self.workspace(repo).discard(path: "folder") }

        #expect(try String(contentsOf: outside.appendingPathComponent("file.txt"), encoding: .utf8) == "keep")
    }
    // MARK: Refusing what moved since it was shown

    @Test func discardRefusesAFileThatChangedSinceItsFingerprint() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("b.txt", Self.lines(20, edits: [10: "seen in the sheet"]))
        let workspace = Self.workspace(repo)
        let shown = try await workspace.fingerprint(of: ["b.txt"])

        // The agent edits again while the sheet is up.
        try repo.write("b.txt", Self.lines(20, edits: [10: "seen in the sheet", 12: "never seen"]))
        await #expect(throws: LeoGitError.changedSinceShown) {
            try await workspace.discard(path: "b.txt", expecting: shown)
        }
        #expect(try repo.read("b.txt") == Self.lines(20, edits: [10: "seen in the sheet", 12: "never seen"]), "nothing discarded")

        // Staging alone moves it too: discard would throw the index version away.
        let again = try await workspace.fingerprint(of: ["b.txt"])
        try await repo.git("add", "b.txt")
        await #expect(throws: LeoGitError.changedSinceShown) {
            try await workspace.discard(path: "b.txt", expecting: again)
        }

        try await workspace.discard(path: "b.txt", expecting: try await workspace.fingerprint(of: ["b.txt"]))
        #expect(try repo.read("b.txt") == Self.lines(20))
    }

    @Test func discardRefusesAnUntrackedFileThatChangedOrWasRemadeSinceItsFingerprint() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("new.txt", "first\n")
        let workspace = Self.workspace(repo)
        let shown = try await workspace.fingerprint(of: ["new.txt"])

        try repo.write("new.txt", "first\nand more\n")
        await #expect(throws: LeoGitError.changedSinceShown) {
            try await workspace.discard(path: "new.txt", expecting: shown)
        }
        #expect(FileManager.default.fileExists(atPath: repo.root.appendingPathComponent("new.txt").path))
    }

    @Test func commitRefusesAnIndexThatMovedSinceItsSignature() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("a.txt", Self.lines(20, edits: [3: "committed edit", 15: "staged edit"]))
        try repo.write("b.txt", Self.lines(20, edits: [10: "staged behind the preview"]))
        let workspace = Self.workspace(repo)
        try await workspace.stageFiles(["a.txt"])
        let shown = try await workspace.indexSignature()
        let before = try await repo.git("rev-parse", "HEAD")

        try await repo.git("add", "b.txt")
        await #expect(throws: LeoGitError.changedSinceShown) {
            try await workspace.commit(message: "Only a", expectingIndex: shown)
        }
        #expect(try await repo.git("rev-parse", "HEAD") == before, "nothing was committed")

        try await workspace.commit(message: "Both", expectingIndex: try await workspace.indexSignature())
        #expect(try await repo.git("rev-parse", "HEAD") != before)
    }

    @Test func aCommitBehindTheFormMovesTheSignature() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("b.txt", Self.lines(20, edits: [10: "staged"]))
        let workspace = Self.workspace(repo)
        try await workspace.stageFiles(["b.txt"])
        let shown = try await workspace.indexSignature()

        try await repo.git("commit", "-q", "-m", "the agent commits first")
        await #expect(throws: LeoGitError.changedSinceShown) {
            try await workspace.commit(message: "Mine", expectingIndex: shown)
        }
    }

    @Test func stagingAnotherHunkOfAStagedFileMovesTheSignature() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("b.txt", Self.lines(20, edits: [10: "first hunk"]))
        let workspace = Self.workspace(repo)
        try await workspace.stageFiles(["b.txt"])
        let shown = try await workspace.indexSignature()
        let before = try await repo.git("rev-parse", "HEAD")

        // Same staged file list, a different blob.
        try repo.write("b.txt", Self.lines(20, edits: [2: "second hunk", 10: "first hunk"]))
        try await repo.git("add", "b.txt")
        await #expect(throws: LeoGitError.changedSinceShown) {
            try await workspace.commit(message: "First hunk", expectingIndex: shown)
        }
        #expect(try await repo.git("rev-parse", "HEAD") == before)
    }

    @Test func theFirstCommitOfANewRepositoryIsSignedAndGuarded() async throws {
        let repo = try await Repo.make()
        try repo.write("a.txt", "a\n")
        try repo.write("b.txt", "b\n")
        let workspace = Self.workspace(repo)
        try await workspace.stageFiles(["a.txt"])
        let shown = try await workspace.indexSignature()

        try await repo.git("add", "b.txt")
        await #expect(throws: LeoGitError.changedSinceShown) {
            try await workspace.commit(message: "Only a", expectingIndex: shown)
        }
        try await workspace.commit(message: "Both", expectingIndex: try await workspace.indexSignature())
        #expect(try await repo.git("log", "--format=%s").trimmingCharacters(in: .newlines) == "Both")
    }

    @Test func theIndexSignatureMovesWithTheIndexNotTheWorktree() async throws {
        let repo = try await Self.featureRepo()
        let workspace = Self.workspace(repo)
        let clean = try await workspace.indexSignature()
        try repo.write("b.txt", Self.lines(20, edits: [10: "unstaged"]))
        #expect(try await workspace.indexSignature() == clean, "a worktree edit isn't the index")
        try await repo.git("add", "b.txt")
        #expect(try await workspace.indexSignature() != clean)
    }
}
#endif
