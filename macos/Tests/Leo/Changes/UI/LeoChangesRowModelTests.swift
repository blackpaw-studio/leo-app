import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// What a navigator row shows for a changed file: its status letter, counts, the orange dot for
/// uncommitted edits, comments, and the Viewed mark; plus the summary and footer lines.
@MainActor
struct LeoChangesRowModelTests {
    /// What the fake returns when the model loads each file's diff: the fixture's own counts and status.
    private static func loadedByPath(_ files: [LeoChangedFile]) -> [String: LeoChangedFile] {
        Dictionary(
            uniqueKeysWithValues: files.map {
                ($0.path, LeoChangesFixtures.loaded($0.path, add: $0.additions, del: $0.deletions, status: $0.diff.status))
            })
    }

    private func openedModel(_ files: [LeoChangedFile], badges: [String: LeoGitBadge] = [:]) async -> LeoChangesModel {
        let source = LeoFakeChangesSource {
            $0.lists[.allChanges] = LeoChangesFixtures.set(files)
            $0.loaded = Self.loadedByPath(files)
            $0.probe = LeoChangesProbe(head: "h1", entries: [], badges: badges)
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        return rig.model
    }

    @Test func statusLetterCountsDotAndComments() async throws {
        let model = await openedModel(
            [
                LeoChangesFixtures.listed("macos/Sources/Tabs.swift", add: 38, del: 14),
                LeoChangesFixtures.listed("macos/Sources/New.swift", add: 46, del: 0, status: .added),
                LeoChangesFixtures.listed("macos/Sources/Old.swift", add: 0, del: 11, status: .deleted),
                LeoChangesFixtures.listed("README.md", add: 1, del: 1),
            ],
            badges: ["macos/Sources/Tabs.swift": .modified])
        let tabs = try #require(model.addComment(path: "macos/Sources/Tabs.swift", side: .new, line: 2, body: "Name this."))
        model.toggleViewed("README.md")

        let rows = LeoChangesRowModel.rows(for: model)

        #expect(rows.map(\.statusLetter) == ["M", "A", "D", "M"])
        let first = try #require(rows.first)
        #expect(first.name == "Tabs.swift")
        #expect(first.folder == "macos/Sources")
        #expect(first.additions == 38 && first.deletions == 14)
        #expect(first.hasUncommittedEdits)
        #expect(first.commentCount == 1)
        #expect(rows[1].hasUncommittedEdits == false)
        #expect(rows[1].commentCount == 0)
        // A top-level file has no folder line.
        #expect(rows[3].folder == "")
        #expect(rows.map(\.isViewed) == [false, false, false, true])
        _ = tabs
    }

    @Test func renamedAndCopiedFilesGetTheirOwnLetters() {
        #expect(LeoChangesRowModel.letter(for: .renamed) == "R")
        #expect(LeoChangesRowModel.letter(for: .copied) == "C")
    }

    @Test func listTimeCountsAreProvisionalUntilTheDiffLoads() {
        let listed = LeoChangesRowModel(
            file: LeoChangesFixtures.listed("new.txt", add: 3, del: 0, status: .added), hasUncommittedEdits: true, commentCount: 0, isViewed: false)
        let loaded = LeoChangesRowModel(
            file: LeoChangesFixtures.loaded("new.txt", add: 3, del: 0, status: .added), hasUncommittedEdits: true, commentCount: 0, isViewed: false)

        #expect(listed.areCountsProvisional)
        #expect(!loaded.areCountsProvisional)
    }

    @Test func aBinaryFileHasNoCounts() {
        let row = LeoChangesRowModel(
            file: LeoChangesFixtures.loaded("logo.png", binary: true), hasUncommittedEdits: false, commentCount: 0, isViewed: false)

        #expect(row.isBinary)
        #expect(row.additions == nil && row.deletions == nil)
    }

    @Test func aNameGitCannotAddressIsMarkedSoItReadsOnly() {
        let lossy = LeoChangesRowModel(
            file: LeoChangesFixtures.listed("bad\u{FFFD}name.txt"), hasUncommittedEdits: false, commentCount: 0, isViewed: false)
        let plain = LeoChangesRowModel(
            file: LeoChangesFixtures.listed("fine.txt"), hasUncommittedEdits: false, commentCount: 0, isViewed: false)

        #expect(!lossy.isUsableWithGit)
        #expect(plain.isUsableWithGit)
    }

    @Test func aRenameShowsWhereItCameFrom() {
        let diff = LeoFileDiff(
            path: "new/Name.swift", oldPath: "old/Name.swift", status: .renamed, similarity: 90, oldMode: nil, newMode: nil,
            isBinary: false, isSubmodule: false, hunks: [], isValidUTF8: true, oldBlob: nil, newBlob: nil)
        let row = LeoChangesRowModel(
            file: LeoChangedFile(diff: diff, state: .loaded, additions: 1, deletions: 1), hasUncommittedEdits: false, commentCount: 0,
            isViewed: false)

        #expect(row.statusLetter == "R")
        #expect(row.renamedFrom == "old/Name.swift")
    }

    @Test func summaryReadsFilesTotalsAndViewed() async {
        let model = await openedModel([
            LeoChangesFixtures.listed("a.txt", add: 100, del: 30), LeoChangesFixtures.listed("b.txt", add: 42, del: 7),
        ])
        model.toggleViewed("a.txt")

        let summary = LeoChangesSummary(model: model)

        #expect(summary.text == "2 files +142 \u{2212}37 \u{00B7} 1 of 2 viewed")
    }

    @Test func summaryUsesTheSingularForOneFile() {
        #expect(LeoChangesSummary(fileCount: 1, additions: 1, deletions: 0, viewedCount: 0).text == "1 file +1 \u{2212}0 \u{00B7} 0 of 1 viewed")
    }

    @Test func footerCountsFilesWithUncommittedEditsAndHidesWhenNone() async {
        let model = await openedModel(
            [LeoChangesFixtures.listed("a.txt"), LeoChangesFixtures.listed("b.txt"), LeoChangesFixtures.listed("c.txt")],
            badges: ["a.txt": .modified, "b.txt": .untracked, "elsewhere.txt": .modified])

        // Only files in the shown set count; a status entry for a file that isn't in it does not.
        #expect(model.uncommittedFileCount == 2)
        #expect(LeoChangesFooter.text(uncommittedCount: 2) == "2 files have uncommitted edits")
        #expect(LeoChangesFooter.text(uncommittedCount: 1) == "1 file has uncommitted edits")
        #expect(LeoChangesFooter.text(uncommittedCount: 0) == nil)
    }
}
