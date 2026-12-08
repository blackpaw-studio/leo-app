#if os(macOS)
import Foundation
import Testing

@testable import LeoKit

/// `LeoGitWorkspace` against a real throwaway repository and the real git CLI.
@Suite(.enabled(if: LeoTestProcessRunner.gitIsInstalled))
struct LeoGitWorkspaceIntegrationTests {
    static let hostileNames = LeoGitCommandTests.hostileNames

    /// A temp repo plus the pieces tests need to poke at it.
    struct Repo {
        let temp: LeoTempDirectory
        let runner: LeoTestProcessRunner
        let workspace: LeoGitWorkspace
        let root: URL

        static func make(initialBranch: String = "main", bare: Bool = false) async throws -> Repo {
            let temp = try LeoTempDirectory()
            let home = temp.url.appendingPathComponent("home")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let root = temp.url.appendingPathComponent("repo")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let runner = LeoTestProcessRunner(home: home)
            let workspace = LeoGitWorkspace(
                runner: runner, directory: root.path, versionCache: LeoGitVersionCache(), sleep: { _ in })
            let repo = Repo(temp: temp, runner: runner, workspace: workspace, root: root)
            if !bare {
                try await repo.git("init", "-q")
                try await repo.git("symbolic-ref", "HEAD", "refs/heads/\(initialBranch)")
            }
            return repo
        }

        @discardableResult
        func git(_ arguments: String...) async throws -> String {
            try await gitArguments(arguments)
        }

        @discardableResult
        func gitArguments(_ arguments: [String]) async throws -> String {
            let result = try await runner.run(
                LeoCommand(
                    argv: ["git"] + arguments, directory: root.path, stdin: nil,
                    timeout: LeoCommandTimeout.read, outputLimit: LeoCommandOutputLimit.diff))
            guard result.status == 0 else {
                Issue.record("git \(arguments.joined(separator: " ")) failed: \(result.stderr)")
                return ""
            }
            return String(lossyUTF8: result.stdout)
        }

        func write(_ name: String, _ text: String) throws {
            try text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }

        func read(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
        }

        func commitAll(_ message: String) async throws {
            try await git("add", "-A")
            try await git("commit", "-q", "-m", message)
        }

        /// Everything named `pwned` anywhere under the temp dir: must stay empty.
        func pwnedFiles() -> [String] {
            let walker = FileManager.default.enumerator(atPath: temp.path)
            return (walker?.allObjects as? [String] ?? []).filter { $0.hasSuffix("pwned") }
        }
    }

    /// A unified patch for one hunk of one file, in the shape `git apply --recount` takes.
    static func patch(for diff: LeoFileDiff, hunk index: Int) -> Data {
        let hunk = diff.hunks[index]
        var text = "diff --git a/\(diff.path) b/\(diff.path)\n--- a/\(diff.path)\n+++ b/\(diff.path)\n"
        text += "@@ -\(hunk.oldStart),\(hunk.oldCount) +\(hunk.newStart),\(hunk.newCount) @@\n"
        for line in hunk.lines {
            switch line.kind {
            case .context: text += " \(line.text)\n"
            case .added: text += "+\(line.text)\n"
            case .removed: text += "-\(line.text)\n"
            case .noNewlineMarker: text += "\(line.text)\n"
            }
        }
        return Data(text.utf8)
    }

    static func numberedLines(_ count: Int, edits: [Int: String] = [:]) -> String {
        (1...count).map { edits[$0] ?? "line \($0)" }.joined(separator: "\n") + "\n"
    }

    // MARK: Hunk staging

    @Test func stageOneOfThreeHunksThenCachedDiffHasExactlyThatHunk() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", Self.numberedLines(40))
        try await repo.commitAll("base")
        try repo.write("f.txt", Self.numberedLines(40, edits: [2: "edit A", 20: "edit B", 38: "edit C"]))

        let diff = try #require(try await repo.workspace.diff(from: "HEAD").first)
        #expect(diff.hunks.count == 3)

        try await repo.workspace.stage(patch: Self.patch(for: diff, hunk: 1))
        let cached = try await repo.git("diff", "--cached", "-U0")
        #expect(cached.contains("+edit B"))
        #expect(!cached.contains("edit A") && !cached.contains("edit C"))
        #expect(cached.components(separatedBy: "\n@@").count - 1 + (cached.hasPrefix("@@") ? 1 : 0) >= 1)
        #expect(cached.split(separator: "\n").filter { $0.hasPrefix("@@") }.count == 1)

        // Unstaging the same patch empties the index diff again.
        try await repo.workspace.unstage(patch: Self.patch(for: diff, hunk: 1))
        #expect(try await repo.git("diff", "--cached").isEmpty)
        // The working tree kept every edit throughout.
        #expect(try repo.read("f.txt").contains("edit A"))
    }

    // MARK: Commit, discard

    @Test func commitKeepsAHashPrefixedSummaryLine() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", "one\n")
        try await repo.workspace.stageFile("f.txt")
        try await repo.workspace.commit(message: "#123 fix the thing\n\nbody text")
        let message = try await repo.git("log", "-1", "--format=%B")
        #expect(message.trimmingCharacters(in: .whitespacesAndNewlines) == "#123 fix the thing\n\nbody text")
    }

    @Test func discardRestoresATrackedFileAndItsIndexEntry() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", "original\n")
        try await repo.commitAll("base")
        try repo.write("f.txt", "changed\n")
        try await repo.git("add", "f.txt")
        try repo.write("f.txt", "changed again\n")

        try await repo.workspace.discard(path: "f.txt")
        #expect(try repo.read("f.txt") == "original\n")
        #expect(try await repo.workspace.status().entries.isEmpty)
    }

    @Test func stagingAndUnstagingAFileRoundTrips() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", "one\n")
        try await repo.commitAll("base")
        try repo.write("f.txt", "two\n")
        try await repo.workspace.stageFile("f.txt")
        #expect(try await repo.workspace.status().entries.first?.index == "M")
        try await repo.workspace.unstageFile("f.txt")
        let entry = try #require(try await repo.workspace.status().entries.first)
        #expect(entry.index == "." && entry.worktree == "M")
    }

    // MARK: Branches

    @Test func mergeBaseOnABranch() async throws {
        let repo = try await Repo.make()
        try repo.write("a.txt", "a\n")
        try await repo.commitAll("one")
        let fork = try await repo.git("rev-parse", "HEAD").trimmingCharacters(in: .newlines)
        try await repo.git("checkout", "-q", "-b", "feature")
        try repo.write("b.txt", "b\n")
        try await repo.commitAll("feature work")
        try await repo.git("checkout", "-q", "main")
        try repo.write("c.txt", "c\n")
        try await repo.commitAll("main moves on")
        try await repo.git("checkout", "-q", "feature")

        #expect(try await repo.workspace.mergeBase(with: "main") == fork)
        #expect(try await repo.workspace.baseRef() == "main")
        #expect(try await repo.workspace.localBranches().sorted() == ["feature", "main"])
        let commits = try await repo.workspace.commits(from: fork)
        #expect(commits.map(\.subject) == ["feature work"])
        let diffs = try await repo.workspace.diff(from: fork)
        #expect(diffs.map(\.path) == ["b.txt"], "only the branch's own change, not main's")
        let numstat = try await repo.workspace.numstat(from: fork)
        #expect(numstat.map(\.path) == ["b.txt"])
    }

    @Test func detachedHeadStillHasAMergeBase() async throws {
        let repo = try await Repo.make()
        try repo.write("a.txt", "a\n")
        try await repo.commitAll("one")
        let first = try await repo.git("rev-parse", "HEAD").trimmingCharacters(in: .newlines)
        try repo.write("a.txt", "b\n")
        try await repo.commitAll("two")
        try await repo.git("checkout", "-q", "--detach", "HEAD")

        let status = try await repo.workspace.status()
        #expect(status.branch.head == .detached)
        #expect(try await repo.workspace.mergeBase(with: first) == first)
    }

    @Test func showOfAMergeCommitIsTheFirstParentDiff() async throws {
        let repo = try await Repo.make()
        try repo.write("a.txt", "a\n")
        try await repo.commitAll("root")
        try await repo.git("checkout", "-q", "-b", "feature")
        try repo.write("feature.txt", "f\n")
        try await repo.commitAll("feature")
        try await repo.git("checkout", "-q", "main")
        try repo.write("main.txt", "m\n")
        try await repo.commitAll("main side")
        try await repo.git("merge", "-q", "--no-ff", "-m", "merge", "feature")
        let merge = try await repo.git("rev-parse", "HEAD").trimmingCharacters(in: .newlines)

        #expect(try await repo.workspace.show(commit: merge).map(\.path) == ["feature.txt"])
    }

    // MARK: Unborn repository

    @Test func unbornRepoStagesUnstagesAndMakesItsFirstCommit() async throws {
        let repo = try await Repo.make()
        try repo.write("first.txt", "one\n")

        try await repo.workspace.stageFile("first.txt")
        var status = try await repo.workspace.status()
        #expect(status.branch.oid == .initial)
        #expect(status.entries.first?.index == "A")

        try await repo.workspace.unstageFile("first.txt")
        status = try await repo.workspace.status()
        #expect(status.entries.first?.kind == .untracked)

        try await repo.workspace.stageFile("first.txt")
        try await repo.workspace.commit(message: "first")
        status = try await repo.workspace.status()
        guard case .commit = status.branch.oid else {
            Issue.record("the first commit should give HEAD an oid")
            return
        }
        #expect(status.entries.isEmpty)
    }

    @Test func emptyTreeMatchesGitsHashAndDiffsAnUnbornHead() async throws {
        let repo = try await Repo.make()
        try repo.write("first.txt", "one\n")
        try await repo.git("add", "first.txt")
        let tree = try await repo.workspace.emptyTree()
        #expect(tree.count == 40 || tree.count == 64)
        let diffs = try await repo.workspace.diff(from: tree)
        #expect(diffs.map(\.path) == ["first.txt"])
        #expect(diffs.first?.status == .added)
    }

    @Test func listFilesWorkspaceScopeIsCwdRelative() async throws {
        let repo = try await Repo.make()
        try FileManager.default.createDirectory(
            at: repo.root.appendingPathComponent("sub/deep"), withIntermediateDirectories: true)
        try repo.write("top.txt", "t\n")
        try repo.write("sub/inner.txt", "i\n")
        try repo.write("sub/deep/leaf.txt", "l\n")
        try await repo.commitAll("base")
        try repo.write("sub/untracked.txt", "u\n")
        let inSub = LeoGitWorkspace(
            runner: repo.runner, directory: repo.root.appendingPathComponent("sub").path,
            versionCache: LeoGitVersionCache(), sleep: { _ in })

        let scoped = try await inSub.listFiles(scope: .workspace)
        #expect(Set(scoped.paths) == ["inner.txt", "deep/leaf.txt", "untracked.txt"])
        let whole = try await inSub.listFiles(scope: .repository)
        #expect(Set(whole.paths) == ["top.txt", "sub/inner.txt", "sub/deep/leaf.txt", "sub/untracked.txt"])
    }

    // MARK: Hostile file names

    @Test func hostileFilenamesAreStagedCommittedAndDiscardedExactly() async throws {
        let repo = try await Repo.make()
        try repo.write("base.txt", "base\n")
        try await repo.commitAll("base")
        for name in Self.hostileNames { try repo.write(name, "one\n") }

        for name in Self.hostileNames { try await repo.workspace.stageFile(name) }
        let staged = try await repo.workspace.status()
        #expect(Set(staged.entries.map(\.path)) == Set(Self.hostileNames))
        #expect(staged.entries.allSatisfy { $0.index == "A" })

        try await repo.workspace.commit(message: "hostile names")
        #expect(try await repo.workspace.status().entries.isEmpty)
        let listed = try await repo.workspace.listFiles()
        #expect(Set(listed.paths) == Set(Self.hostileNames + ["base.txt"]))

        for name in Self.hostileNames { try repo.write(name, "two\n") }
        let diffs = try await repo.workspace.diff(from: "HEAD")
        #expect(Set(diffs.map(\.path)) == Set(Self.hostileNames))
        #expect(diffs.allSatisfy { $0.hunks.count == 1 })

        for name in Self.hostileNames {
            try await repo.workspace.discard(path: name)
            #expect(try repo.read(name) == "one\n", "\(name) was restored exactly, and only it")
        }
        #expect(try await repo.workspace.status().entries.isEmpty)
        #expect(repo.pwnedFiles().isEmpty, "no path was ever interpreted by a shell")
        #expect(try repo.read("base.txt") == "base\n")
    }

    @Test func hostilePatchStagingTouchesOnlyTheNamedFile() async throws {
        let repo = try await Repo.make()
        for name in ["*", ":(top)x", "plain"] { try repo.write(name, Self.numberedLines(30)) }
        try await repo.commitAll("base")
        for name in ["*", ":(top)x", "plain"] { try repo.write(name, Self.numberedLines(30, edits: [3: "edited"])) }

        let diffs = try await repo.workspace.diff(from: "HEAD", paths: ["*"])
        #expect(diffs.map(\.path) == ["*"], "a path of * must match only the file named *")
        try await repo.workspace.stageFile("*")
        let status = try await repo.workspace.status()
        #expect(status.entries.first { $0.path == "*" }?.index == "M")
        #expect(status.entries.first { $0.path == "plain" }?.index == ".")
        #expect(status.entries.first { $0.path == ":(top)x" }?.index == ".")
    }

    // MARK: Blobs and blame

    @Test func blobsComeBackFromHeadAndTheIndex() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", "committed\n")
        try await repo.commitAll("base")
        try repo.write("f.txt", "staged\n")
        try await repo.git("add", "f.txt")
        try repo.write("f.txt", "working\n")

        #expect(try await repo.workspace.blob(rev: "HEAD", path: "f.txt") == Data("committed\n".utf8))
        #expect(try await repo.workspace.indexBlob(path: "f.txt") == Data("staged\n".utf8))
        #expect(try await repo.workspace.blob(rev: "HEAD", path: "missing.txt") == nil)
    }

    @Test func newestCommitTouchingALineComesFromBlame() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", "a\nb\nc\n")
        try await repo.commitAll("first")
        try repo.write("f.txt", "a\nB\nc\n")
        repo.runner.overrides.set(["GIT_COMMITTER_DATE": "2030-01-01T00:00:00+0000"])  // blame ranks by committer time
        try await repo.commitAll("second")
        let second = try await repo.git("rev-parse", "HEAD").trimmingCharacters(in: .newlines)

        #expect(try await repo.workspace.newestCommit(path: "f.txt", lines: 1...3) == second)
        #expect(try await repo.workspace.newestCommit(path: "untracked.txt", lines: 1...1) == nil)
    }

    @Test func blameNeverRunsARepositoryConfiguredTextconvHelper() async throws {
        let repo = try await Repo.make()
        let marker = repo.temp.url.appendingPathComponent("textconv-ran")
        try repo.write(".gitattributes", "*.bin diff=hook\n")
        try repo.write("f.bin", "a\nb\n")
        try await repo.commitAll("first")
        // A cloned repository can carry this in its config; the helper is arbitrary code.
        try await repo.git("config", "diff.hook.textconv", "touch '\(marker.path)'; cat")

        #expect(try await repo.workspace.newestCommit(path: "f.bin", lines: 1...2) != nil)
        #expect(!FileManager.default.fileExists(atPath: marker.path), "blame must not execute textconv helpers")
    }

    // MARK: Errors

    @Test func aFolderThatIsNotARepositoryIsReportedAsSuch() async throws {
        let repo = try await Repo.make(bare: true)
        #expect(try await repo.workspace.repository() == .notARepository)
    }

    @Test func gitStatusPicksUpANestedWorkspaceFolderAsPartOfTheRepo() async throws {
        let repo = try await Repo.make()
        try FileManager.default.createDirectory(at: repo.root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        let nested = LeoGitWorkspace(
            runner: repo.runner, directory: repo.root.appendingPathComponent("sub").path,
            versionCache: LeoGitVersionCache(), sleep: { _ in })
        #expect(try await nested.repository() == .repository(root: repo.root.path))
    }
}
#endif
