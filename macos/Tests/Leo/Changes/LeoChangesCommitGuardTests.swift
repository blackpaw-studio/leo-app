import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Commit never records more than "Commits N files…" said: the index's signature is taken with the
/// status that line counts, and a commit whose index moved since is refused. Real git.
@MainActor
struct LeoChangesCommitGuardTests {
    typealias Real = LeoChangesGitIntegrationTests

    @Test func aFileStagedBehindTheFormIsNotCommitted() async throws {
        let (base, repo) = try await Real.repo()
        defer { try? FileManager.default.removeItem(at: base) }
        try "other\n".write(toFile: repo + "/g.txt", atomically: true, encoding: .utf8)
        let rig = await Real.uncommitted(at: repo)
        await rig.model.git.toggle("f.txt")
        await rig.model.settle()
        #expect(rig.model.git.commitScopeLine == "Commits 1 file to main")
        let before = try await Real.git(["rev-parse", "HEAD"], in: repo)

        // The agent stages another file while the form shows one.
        try await Real.git(["add", "g.txt"], in: repo)
        rig.model.git.summary = "Only f"
        await rig.model.git.commit()
        await rig.model.settle()

        #expect(rig.model.git.actionError == LeoChangesGitController.indexChangedReason)
        #expect(try await Real.git(["rev-parse", "HEAD"], in: repo) == before, "nothing was committed")
        #expect(rig.model.git.commitScopeLine == "Commits 2 files to main", "the refresh shows what is staged now")
        #expect(rig.model.git.summary == "Only f", "the message stays for another try")
    }
}
