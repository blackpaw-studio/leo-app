#if os(macOS)
import Foundation
import Testing

@testable import LeoKit

/// A binary row's sizes come from the tree, against a real repository.
@Suite(.enabled(if: LeoTestProcessRunner.gitIsInstalled))
struct LeoBlobSizeIntegrationTests {
    typealias Repo = LeoGitWorkspaceIntegrationTests.Repo

    @Test func blobSizeReadsTheSizeWithoutTheBytesAndSaysNilForAMissingFile() async throws {
        let repo = try await Repo.make()
        try repo.write("a.bin", String(repeating: "x", count: 12_345))
        try await repo.commitAll("base")
        let workspace = LeoChangesIntegrationTests.workspace(repo)

        #expect(try await workspace.blobSize(rev: "HEAD", path: "a.bin") == 12_345)
        #expect(try await workspace.blobSize(rev: "HEAD", path: "gone.bin") == nil)
    }

    @Test func binarySizesNameTheScopesOldSideAndACommitsNewSide() async throws {
        let repo = try await Repo.make()
        try repo.write("a.bin", String(repeating: "x", count: 1_000))
        try await repo.commitAll("base")
        try repo.write("a.bin", String(repeating: "y", count: 2_000))
        try await repo.commitAll("grow")
        let workspace = LeoChangesIntegrationTests.workspace(repo)
        let head = try await repo.git("rev-parse", "HEAD").trimmingCharacters(in: .newlines)

        let commit = try await workspace.changes(in: .commit(head))
        let sizes = await workspace.binarySizes(of: "a.bin", in: commit)
        #expect(sizes == LeoBinarySizes(old: 1_000, new: 2_000))

        let uncommitted = try await workspace.changes(in: .uncommitted)
        let working = await workspace.binarySizes(of: "a.bin", in: uncommitted)
        #expect(working == LeoBinarySizes(old: 2_000, new: nil), "the working file's size is on disk, not in git")
    }
}
#endif
