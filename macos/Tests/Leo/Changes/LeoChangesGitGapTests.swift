import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Hunk shapes the patch builder handles at its edges, staged through the model with real git, and
/// a hook that refuses a commit: git is the judge of what reached the index.
@MainActor
struct LeoChangesGitGapTests {
    typealias Real = LeoChangesGitIntegrationTests

    /// The model's shown hunks of f.txt.
    private static func hunks(_ rig: LeoChangesRig) throws -> [LeoHunk] {
        try #require(rig.model.files.first { $0.path == "f.txt" }).diff.hunks
    }

    @Test func aPureDeletionHunkStagesOnlyThoseRemovals() async throws {
        var lines = (1...40).map { "line \($0)" }
        lines[1] = "edit A"
        lines[37] = "edit C"
        lines.removeSubrange(18...20)  // lines 19-21 go, nothing replaces them
        let (base, repo) = try await Real.repo(lines.map { $0 + "\n" }.joined())
        defer { try? FileManager.default.removeItem(at: base) }
        let rig = await Real.uncommitted(at: repo)
        let hunks = try Self.hunks(rig)
        try #require(hunks.count == 3)

        await rig.model.git.stageHunk(hunks[1], path: "f.txt")
        await rig.model.settle()

        #expect(rig.model.git.actionError == nil)
        let cached = try await Real.git(["diff", "--cached", "-U0"], in: repo)
        #expect(cached.contains("-line 19\n-line 20\n-line 21\n"))
        #expect(!cached.contains("edit A") && !cached.contains("edit C"))
        let added = cached.split(separator: "\n").filter { $0.hasPrefix("+") && !$0.hasPrefix("+++") }
        #expect(added.isEmpty, "a pure deletion adds nothing")
    }

    @Test func theEndOfFileHunkStagesOnlyTheAppendedLines() async throws {
        let edited = LeoGitFixtures.lines(40, edits: [2: "edit A"]) + "tail 1\ntail 2\n"
        let (base, repo) = try await Real.repo(edited)
        defer { try? FileManager.default.removeItem(at: base) }
        let rig = await Real.uncommitted(at: repo)
        let hunks = try Self.hunks(rig)
        try #require(hunks.count == 2)

        await rig.model.git.stageHunk(hunks[1], path: "f.txt")
        await rig.model.settle()

        #expect(rig.model.git.actionError == nil)
        let cached = try await Real.git(["diff", "--cached", "-U0"], in: repo)
        #expect(cached.contains("+tail 1\n+tail 2\n"))
        #expect(!cached.contains("edit A"))
        let staged = try await Real.git(["show", ":f.txt"], in: repo)
        #expect(staged == LeoGitFixtures.lines(40) + "tail 1\ntail 2\n", "appended after the last line, nothing else")
    }

    @Test func aRefusingPreCommitHookLeavesTheIndexAndTheMessage() async throws {
        let (base, repo) = try await Real.repo()
        defer { try? FileManager.default.removeItem(at: base) }
        let hook = repo + "/.git/hooks/pre-commit"
        try "#!/bin/sh\necho 'lint: 2 problems'\nexit 1\n".write(toFile: hook, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook)
        let rig = await Real.uncommitted(at: repo)
        await rig.model.git.toggle("f.txt")
        await rig.model.settle()
        let cached = try await Real.git(["diff", "--cached"], in: repo)
        let before = try await Real.git(["rev-parse", "HEAD"], in: repo)

        rig.model.git.summary = "Blocked by lint"
        await rig.model.git.commit()
        await rig.model.settle()

        #expect(rig.model.git.commitFailure?.contains("lint: 2 problems") == true)
        #expect(try await Real.git(["rev-parse", "HEAD"], in: repo) == before)
        #expect(try await Real.git(["diff", "--cached"], in: repo) == cached, "the index is as it was")
        #expect(rig.model.git.summary == "Blocked by lint")
    }
}
