import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Light git end to end: the Uncommitted model on a real repository, staging one hunk of three
/// and committing it, with git itself as the judge of what happened.
@MainActor
struct LeoChangesGitIntegrationTests {
    static let head = LeoGitFixtures.lines(40)
    static let worktree = LeoGitFixtures.lines(40, edits: [2: "edit A", 20: "edit B", 38: "edit C"])

    @discardableResult
    static func git(_ args: [String], in directory: String) async throws -> String {
        let result = try await LeoLocalCommandRunner().run(LeoExecTestSupport.command(["git"] + args, directory: directory))
        #expect(result.status == 0, "git \(args) failed: \(result.stderr)")
        return String(bytes: result.stdout, encoding: .utf8) ?? ""
    }

    /// A repository with `f.txt` committed, then edited in three places (or as `edited`).
    static func repo(_ edited: String = worktree) async throws -> (base: URL, path: String) {
        let base = try LeoExecTestSupport.temporaryDirectory()
        let repo = LeoExecTestSupport.realPath(base) + "/repo"
        try FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
        for args in [["init", "-q", "-b", "main"], ["config", "user.email", "t@example.com"], ["config", "user.name", "T"]] {
            _ = try await git(args, in: repo)
        }
        try head.write(toFile: repo + "/f.txt", atomically: true, encoding: .utf8)
        _ = try await git(["add", "."], in: repo)
        _ = try await git(["commit", "-q", "-m", "init"], in: repo)
        try edited.write(toFile: repo + "/f.txt", atomically: true, encoding: .utf8)
        return (base, repo)
    }

    static func uncommitted(at repo: String) async -> LeoChangesRig {
        let workspace = LeoGitWorkspace(
            runner: LeoLocalCommandRunner(), directory: repo, versionCache: LeoGitVersionCache(), files: LeoFileAccessor.local(),
            sleep: { _ in })
        let source = LeoGitChangesSource(workspace: workspace, files: LeoFileAccessor.local(), onTransportFailure: {})
        let rig = LeoChangesRig(LeoFakeChangesSource(), configure: { $0.source = { source } })
        await rig.model.open()
        await rig.model.setScope(.uncommitted)
        await rig.model.settle()
        return rig
    }

    /// The shown (HEAD → worktree) hunk with the middle edit.
    private static func middleHunk(_ rig: LeoChangesRig) throws -> LeoHunk {
        let hunks = try #require(rig.model.files.first { $0.path == "f.txt" }).diff.hunks
        try #require(hunks.count == 3)
        return hunks[1]
    }

    @Test func stagingOneHunkOfThreeShowsOneOfThreeStaged() async throws {
        let (base, repo) = try await Self.repo()
        defer { try? FileManager.default.removeItem(at: base) }
        let rig = await Self.uncommitted(at: repo)

        await rig.model.git.stageHunk(try Self.middleHunk(rig), path: "f.txt")
        await rig.model.settle()

        #expect(rig.model.git.actionError == nil)
        let cached = try await Self.git(["diff", "--cached"], in: repo)
        #expect(cached.contains("+edit B"))
        #expect(!cached.contains("edit A") && !cached.contains("edit C"), "only the shown hunk reaches the index")
        let row = LeoChangesRowModel.rows(for: rig.model).first { $0.path == "f.txt" }
        #expect(row?.stage == .partly)
        #expect(row?.stageSubtitle == "1 of 3 hunks staged")
    }

    @Test func stageAllStagesTheRestWhenAnUntrackedFileVanishesBeforeTheClick() async throws {
        let (base, repo) = try await Self.repo()
        defer { try? FileManager.default.removeItem(at: base) }
        try "scratch\n".write(toFile: repo + "/gone.txt", atomically: true, encoding: .utf8)
        let rig = await Self.uncommitted(at: repo)
        #expect(Set(rig.model.files.map(\.path)) == ["f.txt", "gone.txt"])

        try FileManager.default.removeItem(atPath: repo + "/gone.txt")
        await rig.model.git.stageAll()
        await rig.model.settle()

        #expect(rig.model.git.actionError == nil)
        #expect(try await Self.git(["diff", "--cached", "--name-only"], in: repo) == "f.txt\n")
    }

    @Test func committingLeavesTheRemainderUncommitted() async throws {
        let (base, repo) = try await Self.repo()
        defer { try? FileManager.default.removeItem(at: base) }
        let rig = await Self.uncommitted(at: repo)
        await rig.model.git.stageHunk(try Self.middleHunk(rig), path: "f.txt")
        await rig.model.settle()

        rig.model.git.summary = "Edit B"
        await rig.model.git.commit()
        await rig.model.settle()

        #expect(rig.model.git.commitFailure == nil && rig.model.git.actionError == nil)
        #expect(try await Self.git(["log", "-1", "--format=%s"], in: repo) == "Edit B\n")
        let remainder = try #require(rig.model.files.first { $0.path == "f.txt" })
        #expect(remainder.diff.hunks.count == 2, "A and C are still uncommitted")
        #expect(LeoChangesRowModel.rows(for: rig.model).first?.stage == .unstaged)
        #expect(rig.model.git.summary.isEmpty, "the form clears after a commit")
    }
}
