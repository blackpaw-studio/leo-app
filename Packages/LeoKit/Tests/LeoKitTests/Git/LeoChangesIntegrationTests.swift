#if os(macOS)
import Foundation
import Testing

@testable import LeoKit

/// Scope loading against a real throwaway repository and the real git CLI.
/// (`originChipsMatchGitBlame` and `stageOneOfThreeLeavesOnlyItInCached` arrive when the
/// classifier and patch-builder steps merge.)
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

    @Test func blobsAreNilOnlyWhenTheFileIsReallyAbsent() async throws {
        let repo = try await Self.featureRepo()
        try repo.write("fresh.txt", "untracked\n")
        let workspace = Self.workspace(repo)

        #expect(try await workspace.blob(rev: "HEAD", path: "nope.txt") == nil)
        #expect(try await workspace.blob(rev: "HEAD", path: "fresh.txt") == nil, "on disk, but not in HEAD")
        #expect(try await workspace.indexBlob(path: "fresh.txt") == nil, "on disk, but not in the index")
        await #expect(throws: LeoGitError.self) { try await workspace.blob(rev: "no-such-ref", path: "a.txt") }
        await #expect(throws: LeoGitError.self) { try await workspace.blob(rev: "HEAD~99", path: "a.txt") }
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
}
#endif
