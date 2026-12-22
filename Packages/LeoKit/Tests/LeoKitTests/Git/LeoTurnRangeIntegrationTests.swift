#if os(macOS)
import Foundation
import Testing

@testable import LeoKit

/// The `.turn` scope against a real repository: a turn is the diff between two snapshot commits.
@Suite(.enabled(if: LeoTestProcessRunner.gitIsInstalled))
struct LeoTurnRangeIntegrationTests {
    typealias Repo = LeoGitWorkspaceIntegrationTests.Repo

    private static func head(_ repo: Repo) async throws -> String {
        try await repo.git("rev-parse", "HEAD").trimmingCharacters(in: .newlines)
    }

    /// A turn that edits, adds, deletes, renames, changes a binary and reindents one file, followed
    /// by later work the turn must not show.
    private static func turnRepo() async throws -> (Repo, LeoTurnRange) {
        let repo = try await Repo.make()
        try repo.write("edit.txt", LeoChangesIntegrationTests.lines(20))
        try repo.write("gone.txt", "going\n")
        try repo.write("old name.txt", LeoChangesIntegrationTests.lines(12))
        try repo.write("space.txt", "one\ntwo\n")
        try Data([0, 1, 2]).write(to: repo.root.appendingPathComponent("blob.bin"))
        try await repo.commitAll("baseline")
        let baseline = try await head(repo)

        try repo.write("edit.txt", LeoChangesIntegrationTests.lines(20, edits: [3: "turn edit"]))
        try repo.write("added.txt", "new\n")
        try FileManager.default.removeItem(at: repo.root.appendingPathComponent("gone.txt"))
        try await repo.git("mv", "old name.txt", "new name.txt")
        try repo.write("space.txt", "one\n    two\n")
        try Data([0, 1, 2, 3, 4]).write(to: repo.root.appendingPathComponent("blob.bin"))
        try await repo.commitAll("end")
        let range = LeoTurnRange(seq: 3, baseline: baseline, end: try await head(repo))

        try repo.write("edit.txt", "rewritten later\n")
        try repo.write("later.txt", "untracked\n")
        return (repo, range)
    }

    private static func workspace(_ repo: Repo) -> LeoGitWorkspace { LeoChangesIntegrationTests.workspace(repo) }

    @Test func theTurnShowsOnlyWhatChangedBetweenItsSnapshots() async throws {
        let (repo, range) = try await Self.turnRepo()

        let set = try await Self.workspace(repo).changes(in: .turn(range))

        #expect(set.scope == .turn(range) && set.base == nil && set.mergeBase == nil && set.fallback == nil)
        let byPath = Dictionary(uniqueKeysWithValues: set.files.map { ($0.path, $0) })
        #expect(Set(byPath.keys) == ["edit.txt", "added.txt", "gone.txt", "new name.txt", "space.txt", "blob.bin"])
        #expect(byPath["added.txt"]?.diff.status == .added)
        #expect(byPath["gone.txt"]?.diff.status == .deleted)
        #expect(byPath["new name.txt"]?.diff.status == .renamed && byPath["new name.txt"]?.diff.oldPath == "old name.txt")
        #expect(byPath["blob.bin"]?.diff.isBinary == true)
        let added = byPath["edit.txt"]?.diff.hunks.flatMap(\.lines).filter { $0.kind == .added }.map(\.text)
        #expect(added == ["turn edit"])
        #expect(set.files.allSatisfy { $0.state == .loaded })
    }

    @Test func versionsAndBinarySizesComeFromTheTwoSnapshots() async throws {
        let (repo, range) = try await Self.turnRepo()
        let workspace = Self.workspace(repo)
        let set = try await workspace.changeList(in: .turn(range))

        let versions = await workspace.versions(of: "edit.txt", in: set)
        let end = LeoChangesIntegrationTests.lines(20, edits: [3: "turn edit"])
        #expect(try await versions.mergeBase() == .text(LeoChangesIntegrationTests.lines(20)))
        #expect(try await versions.head() == .text(end))
        #expect(try await versions.index() == .text(end))

        let renamed = await workspace.versions(of: "new name.txt", oldPath: "old name.txt", in: set)
        #expect(try await renamed.mergeBase() == .text(LeoChangesIntegrationTests.lines(12)))
        let gone = await workspace.versions(of: "gone.txt", in: set)
        #expect(try await gone.head() == .absent)
        #expect(await workspace.binarySizes(of: "blob.bin", in: set) == LeoBinarySizes(old: 3, new: 5))
    }

    /// The undo confirmation lists these rows, so a whitespace-only file can't be left out.
    @Test func hideWhitespaceStillListsAWhitespaceOnlyFileAndHidesItsHunks() async throws {
        let (repo, range) = try await Self.turnRepo()
        let workspace = Self.workspace(repo)

        let set = try await workspace.changes(in: .turn(range), hideWhitespace: true)

        let file = try #require(set.files.first { $0.path == "space.txt" })
        #expect(file.state == .loaded && file.diff.hunks.isEmpty)
    }

    @Test(arguments: ["0123456789012345678901234567890123456789", "--output=pwned", "HEAD", ""])
    func anUnsafeOrMissingSnapshotThrows(commit: String) async throws {
        let (repo, range) = try await Self.turnRepo()
        let workspace = Self.workspace(repo)

        for bad in [
            LeoTurnRange(seq: 1, baseline: commit, end: range.end),
            LeoTurnRange(seq: 1, baseline: range.baseline, end: commit)
        ] {
            await #expect(throws: LeoGitError.self) { _ = try await workspace.changes(in: .turn(bad)) }
        }
        #expect(repo.pwnedFiles().isEmpty)
    }
}
#endif
