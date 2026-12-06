import Foundation
import Testing

@testable import LeoKit

/// The spec's edge-case table, one test per row the other suites don't cover: what a row says
/// when it has no diff, what the list does past its limit, what the offline copy reads, and what
/// the empty states say.
struct LeoChangesEdgeStateTests {
    static func diff(
        _ path: String = "a.bin", old: String? = nil, status: LeoFileChangeStatus = .modified, oldMode: String? = "100644",
        newMode: String? = "100644", binary: Bool = false, submodule: Bool = false, utf8: Bool = true, hunks: [LeoHunk] = []
    ) -> LeoFileDiff {
        LeoFileDiff(
            path: path, oldPath: old, status: status, similarity: nil, oldMode: oldMode, newMode: newMode, isBinary: binary,
            isSubmodule: submodule, hunks: hunks, isValidUTF8: utf8, oldBlob: nil, newBlob: nil)
    }

    static func file(_ diff: LeoFileDiff, state: LeoChangedFile.LoadState = .loaded) -> LeoChangedFile {
        LeoChangedFile(diff: diff, state: state, additions: nil, deletions: nil)
    }

    // MARK: Binary

    @Test func binaryRowSaysBothSizesAndOffersOpen() {
        let note = LeoFileNote.describe(Self.file(Self.diff(binary: true)), sizes: LeoBinarySizes(old: 12_288, new: 14_336))
        #expect(note == LeoFileNote(message: "Binary file changed (12 KB \u{2192} 14 KB)", actions: [.open]))
    }

    @Test func binaryRowWithoutSizesStillSaysItChanged() {
        let note = LeoFileNote.describe(Self.file(Self.diff(binary: true)), sizes: nil)
        #expect(note?.message == "Binary file changed")
    }

    @Test func addedAndDeletedBinaryNameOneSizeAndADeletedOneCannotBeOpened() {
        let added = LeoFileNote.describe(Self.file(Self.diff(status: .added, binary: true)), sizes: LeoBinarySizes(old: nil, new: 2_048))
        #expect(added == LeoFileNote(message: "Binary file added (2 KB)", actions: [.open]))
        let deleted = LeoFileNote.describe(Self.file(Self.diff(status: .deleted, binary: true)), sizes: LeoBinarySizes(old: 900, new: nil))
        #expect(deleted == LeoFileNote(message: "Binary file deleted (900 B)", actions: []))
    }

    // MARK: Submodule, mode-only, encoding

    @Test func submoduleRowIsOneLineWithTheCommitsWhenGitPrintedThem() {
        func line(_ kind: LeoHunkLine.Kind, _ text: String) -> LeoHunkLine {
            LeoHunkLine(kind: kind, text: text, oldNumber: nil, newNumber: nil)
        }
        let hunk = LeoHunk(
            oldStart: 1, oldCount: 1, newStart: 1, newCount: 1, symbol: "",
            lines: [line(.removed, "Subproject commit 1234567890abcdef"), line(.added, "Subproject commit fedcba0987654321")])
        let withCommits = LeoFileNote.describe(Self.file(Self.diff("vendor/lib", submodule: true, hunks: [hunk])), sizes: nil)
        #expect(withCommits == LeoFileNote(message: "Submodule changed (1234567 \u{2192} fedcba0)", actions: []))
        #expect(LeoFileNote.describe(Self.file(Self.diff("vendor/lib", submodule: true)), sizes: nil)?.message == "Submodule changed")
    }

    @Test func modeOnlyRowSaysTheModes() {
        let note = LeoFileNote.describe(Self.file(Self.diff("run.sh", oldMode: "100644", newMode: "100755")), sizes: nil)
        #expect(note == LeoFileNote(message: "File mode changed (644 \u{2192} 755)", actions: [.open]))
    }

    @Test func aFileWithHunksIsNotAModeOnlyRow() {
        let hunk = LeoHunk(oldStart: 1, oldCount: 0, newStart: 1, newCount: 0, symbol: "", lines: [])
        #expect(LeoFileNote.describe(Self.file(Self.diff(oldMode: "100644", newMode: "100755", hunks: [hunk])), sizes: nil) == nil)
    }

    @Test func undecodableTextSaysSoAndOffersOpen() {
        let note = LeoFileNote.describe(Self.file(Self.diff("latin1.txt", utf8: false)), sizes: nil)
        #expect(note == LeoFileNote(message: "Can't show a diff for this encoding", actions: [.open]))
    }

    // MARK: Large, loading, failed

    @Test func largeFileOffersLoadAnyway() {
        let note = LeoFileNote.describe(Self.file(Self.diff("big.txt"), state: .large), sizes: nil)
        #expect(note == LeoFileNote(message: "Large diff", actions: [.loadAnyway, .open]))
    }

    @Test func aFileNotLoadedYetHasNoActions() {
        let note = LeoFileNote.describe(Self.file(Self.diff("a.txt"), state: .listed), sizes: nil)
        #expect(note == LeoFileNote(message: "Loading\u{2026}", actions: []))
    }

    @Test func aLoadedTextFileHasNoNote() {
        #expect(LeoFileNote.describe(Self.file(Self.diff("a.txt")), sizes: nil) == nil)
    }

    // MARK: More than 1,000 files

    @Test func listPastTheLimitShowsTheFirstThousandAndCountsTheRest() {
        let files = (0..<1_037).map { Self.file(Self.diff("f\($0).txt")) }
        let limited = LeoChangesFileLimit.apply(files)
        #expect(limited.shown.count == 1_000)
        #expect(limited.shown.first?.path == "f0.txt")
        #expect(limited.hidden == 37)
        #expect(limited.moreText == "and 37 more \u{00B7} Show All")
    }

    @Test func listWithinTheLimitHidesNothing() {
        let limited = LeoChangesFileLimit.apply((0..<1_000).map { Self.file(Self.diff("f\($0).txt")) })
        #expect(limited.hidden == 0)
        #expect(limited.moreText == nil)
    }

    // MARK: Offline

    @Test func cachedAgeReadsInMinutesThenHoursThenDays() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func age(_ seconds: TimeInterval) -> String { LeoChangesOffline.cachedText(capturedAt: now.addingTimeInterval(-seconds), now: now) }
        #expect(age(20) == "as of just now \u{00B7} cached")
        #expect(age(4 * 60 + 10) == "as of 4 min ago \u{00B7} cached")
        #expect(age(3 * 3_600) == "as of 3 h ago \u{00B7} cached")
        #expect(age(2 * 86_400) == "as of 2 d ago \u{00B7} cached")
        #expect(age(-30) == "as of just now \u{00B7} cached", "a clock that ran backwards")
    }

    @Test func bannerNamesTheMachineAndWhatComesBack() {
        let banner = LeoChangesOffline.banner(machine: "Dionysus", age: "4 min ago")
        #expect(banner.title == "Can't reach Dionysus.")
        #expect(banner.detail == "Showing changes as of 4 min ago. Stage, Revert and edits come back when it reconnects.")
    }

    @Test func theOfflineTitleIsOneStringTheBannerAndTheNavigatorShare() {
        #expect(LeoChangesOffline.title(machine: "Dionysus") == "Can't reach Dionysus.")
        #expect(LeoChangesOffline.banner(machine: "Dionysus", age: "4 min ago").title == LeoChangesOffline.title(machine: "Dionysus"))
    }

    @Test func editingIsReadOnlyOfflineWithTheMachineNamed() {
        let reason = LeoHunkActions.editReadOnlyReason(
            scope: .allChanges, isInline: false, hidesWhitespace: false, isLossyPath: false, offlineMachine: "Dionysus")
        #expect(reason == "Dionysus is offline")
    }

    // MARK: Empty states

    @Test func notARepositoryAndAnUnsafeOneSayTheSameThing() {
        #expect(LeoChangesEmptyState.message(for: LeoGitError.notARepository, machine: "Dionysus") == "Not a git repository")
        #expect(LeoChangesEmptyState.message(for: LeoGitError.unsafeRepository, machine: "Dionysus") == "Not a git repository")
    }

    @Test func missingOrOldGitNamesTheMachine() {
        let needed = "git 2.23 or later is needed on Dionysus"
        #expect(LeoChangesEmptyState.message(for: LeoGitError.gitMissing, machine: "Dionysus") == needed)
        #expect(LeoChangesEmptyState.message(for: LeoGitError.gitTooOld(LeoGitVersion(2, 20, 0)), machine: "Dionysus") == needed)
    }

    @Test func noWorkspaceKeepsTheBrowsersWording() {
        #expect(LeoChangesEmptyState.noWorkspace == "This agent hasn't reported a workspace.")
    }

    @Test func otherErrorsAreNotAnEmptyState() {
        #expect(LeoChangesEmptyState.message(for: LeoGitError.indexLocked, machine: "Dionysus") == nil)
    }
}
