import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoChangesModelTests {
    private typealias Fx = LeoChangesFixtures

    /// A source whose All changes list is `files` (as listed rows), with `loaded` as their diffs.
    private func source(
        _ files: [LeoChangedFile], loaded: [LeoChangedFile] = [], scope: LeoDiffScope = .allChanges, set: LeoChangeSet? = nil
    ) -> LeoFakeChangesSource {
        LeoFakeChangesSource { state in
            state.lists[scope] = set ?? Fx.set(files, scope: scope)
            for file in loaded { state.loaded[file.path] = file }
        }
    }

    private func list(_ source: LeoFakeChangesSource, _ files: [LeoChangedFile], scope: LeoDiffScope = .allChanges, probe: LeoChangesProbe? = nil) {
        source.update { state in
            state.lists[scope] = Fx.set(files, scope: scope)
            if let probe { state.probe = probe }
        }
    }

    // MARK: Loading

    @Test func openLoadsAllChanges() async throws {
        let source = source([Fx.listed("a.swift"), Fx.listed("b.swift", add: 4, del: 0)], loaded: [Fx.loaded("a.swift"), Fx.loaded("b.swift", add: 4, del: 0)])
        let rig = LeoChangesRig(source)

        await rig.model.open()

        #expect(rig.model.phase == .ready)
        #expect(rig.model.scope == .allChanges)
        #expect(rig.model.files.map(\.path) == ["a.swift", "b.swift"])
        #expect(rig.model.files.allSatisfy { $0.state == .loaded && !$0.diff.hunks.isEmpty })
        #expect(rig.model.changeSet?.totals == LeoChangeTotals(fileCount: 2, additions: 5, deletions: 1))
        #expect(source.calls.contains(.list(.allChanges)))
        #expect(source.diffCalls == [["a.swift", "b.swift"]])
    }

    @Test func diffsLoadInBatchesOfFiftyAndTheListShowsFirst() async {
        let files = (0..<120).map { Fx.listed(String(format: "f%03d.swift", $0)) }
        let source = source(files)
        let rig = LeoChangesRig(source)

        await rig.model.open()

        #expect(source.diffCalls.map(\.count) == [50, 50, 20])
        #expect(source.diffCalls.flatMap { $0 } == files.map(\.path))
        #expect(rig.model.files.allSatisfy { $0.state == .loaded })
        #expect(!rig.model.isLoading)
    }

    @Test func untrackedRowsAreLoadedLikeAnyListedFileAndTheirTotalsStopBeingProvisional() async {
        let untracked = LeoChangedFile(
            diff: Fx.diff("new.swift", status: .added).withoutHunks, state: .listed, additions: nil, deletions: nil)
        let source = source(
            [untracked], loaded: [Fx.loaded("new.swift", old: [], new: ["1", "2", "3"], add: 3, del: 0, status: .added)])
        let rig = LeoChangesRig(source)

        await rig.model.open()

        #expect(source.diffCalls == [["new.swift"]])
        #expect(rig.model.files.first?.diff.hunks.isEmpty == false)
        #expect(rig.model.changeSet?.totals.additions == 3)
    }

    @Test func aLargeFileWaitsForLoadAnyway() async {
        let large = LeoChangedFile(diff: Fx.diff("big.swift").withoutHunks, state: .large, additions: 9_000, deletions: 0)
        let source = source([large, Fx.listed("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        #expect(rig.model.files.first?.state == .large)
        #expect(source.diffCalls == [["a.swift"]])

        await rig.model.loadAnyway("big.swift")

        #expect(source.calls.last == .diffs(["big.swift"], includeLarge: true))
        #expect(rig.model.files.first?.state == .loaded)
    }

    @Test func aFileGitCouldNotDiffShowsFailedAndTheRestStillLoad() async {
        let source = source([Fx.listed("a.swift"), Fx.listed("bad.swift")])
        source.update { $0.diffFailures[["a.swift", "bad.swift"]] = LeoGitError.command(.outputTooLarge) }
        source.update { $0.diffFailures[["bad.swift"]] = LeoGitError.command(.outputTooLarge) }
        let rig = LeoChangesRig(source)

        await rig.model.open()

        #expect(rig.model.files.first { $0.path == "a.swift" }?.state == .loaded)
        if case .failed = rig.model.files.first(where: { $0.path == "bad.swift" })?.state {} else { Issue.record("bad.swift should be failed") }
        #expect(source.diffCalls == [["a.swift", "bad.swift"], ["a.swift"], ["bad.swift"]])
    }

    @Test func notARepositoryIsReportedNotRetriedAsAnError() async {
        let source = LeoFakeChangesSource { $0.root = nil }
        let rig = LeoChangesRig(source)

        await rig.model.open()

        #expect(rig.model.phase == .notRepository)
        #expect(source.listCalls == 0)
    }

    // MARK: Scope fallbacks

    @Test func noCommonAncestorFallsBackToUncommittedAndTheMessageSaysSo() async {
        let set = Fx.set([Fx.listed("a.swift")], scope: .allChanges, base: "origin/main", fallback: .noCommonAncestor(base: "origin/main"))
        let rig = LeoChangesRig(source([], loaded: [Fx.loaded("a.swift")], set: set))

        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "hmm")
        await rig.model.sendReview()

        #expect(rig.model.scope == .allChanges)
        #expect(rig.model.effectiveScope == .uncommitted)
        #expect(rig.sentTexts.count == 1)
        #expect(rig.sentTexts.first?.hasPrefix("Review of your changes (Uncommitted changes, 1 file, 1 comment):") == true)
        #expect(rig.sentTexts.first?.contains(" vs ") == false)
    }

    @Test func noBaseBranchFallsBackToUncommittedToo() async {
        let set = Fx.set([Fx.listed("a.swift")], scope: .allChanges, base: nil, fallback: .noBaseBranch)
        let rig = LeoChangesRig(source([], loaded: [Fx.loaded("a.swift")], set: set))

        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "hmm")
        await rig.model.sendReview()

        #expect(rig.model.effectiveScope == .uncommitted)
        #expect(rig.sentTexts.first?.contains("Uncommitted changes") == true)
        #expect(rig.sentTexts.first?.contains(" vs ") == false)
    }

    @Test func aNormalAllChangesMessageNamesTheBase() async {
        let rig = LeoChangesRig(source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")]))
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "hmm")

        await rig.model.sendReview()

        #expect(rig.model.effectiveScope == .allChanges)
        #expect(rig.sentTexts.first?.contains("All changes vs main") == true)
    }

    // MARK: Refresh triggers

    @Test func agentLeavingWorkingRefreshes() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.working.send(true)
        source.clearCalls()
        list(source, [Fx.listed("a.swift"), Fx.listed("b.swift")])

        rig.working.send(false)
        await leoWaitUntil { rig.model.files.count == 2 && !rig.model.isLoading }

        #expect(rig.model.files.map(\.path) == ["a.swift", "b.swift"])
        // Leaving Working is the exact refresh: even the file whose list entry looks the same is refetched.
        #expect(source.diffCalls == [["a.swift", "b.swift"]])
    }

    @Test func workingWithoutLeavingDoesNotRefresh() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        source.clearCalls()

        rig.working.send(true)
        await rig.model.settle()

        #expect(source.calls.isEmpty)
    }

    @Test func leavingWorkingBeforeTheTabWasEverOpenedDoesNothing() async {
        let source = source([Fx.listed("a.swift")])
        let rig = LeoChangesRig(source)

        rig.working.send(true)
        rig.working.send(false)
        await rig.model.settle()

        #expect(source.calls.isEmpty)
    }

    @Test func saveInThisRowRefreshes() async {
        let source = source([Fx.listed("a.swift"), Fx.listed("b.swift")], loaded: [Fx.loaded("a.swift"), Fx.loaded("b.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        source.clearCalls()
        source.update { $0.loaded["a.swift"] = Fx.loaded("a.swift", new: ["a", "edited", "c"]) }

        rig.saves.send(LeoEditorFileID(host: .local, path: "/repo/a.swift"))
        await leoWaitUntil { rig.model.files.first?.diff.hunks.first?.lines.contains { $0.text == "edited" } == true }

        // The saved file is refetched even though its list entry is unchanged; the other one is not.
        #expect(source.diffCalls == [["a.swift"]])
    }

    @Test func aSaveOutsideTheWorkspaceOrOnAnotherHostDoesNotRefresh() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        source.clearCalls()

        rig.saves.send(LeoEditorFileID(host: .local, path: "/elsewhere/a.swift"))
        rig.saves.send(LeoEditorFileID(host: .remote("box"), path: "/repo/a.swift"))
        rig.saves.send(LeoEditorFileID(host: .local, path: "/repo-two/a.swift"))
        await rig.model.settle()

        #expect(source.calls.isEmpty)
    }

    @Test func manualRefreshRefetchesEveryFile() async {
        let source = source([Fx.listed("a.swift"), Fx.listed("b.swift")], loaded: [Fx.loaded("a.swift"), Fx.loaded("b.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        source.clearCalls()

        await rig.model.refresh(.manual)

        #expect(source.diffCalls == [["a.swift", "b.swift"]])
    }

    // MARK: Poll

    @Test func pollEvery3sOnlyWhileVisibleAndWorking() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()

        // Visible but idle, and working but hidden: no poll.
        rig.model.setVisible(true)
        #expect(!rig.model.isPolling)
        rig.model.setVisible(false)
        rig.working.send(true)
        #expect(!rig.model.isPolling)
        #expect(rig.sleeper.pending == 0)

        // Both: it parks on the 3 s clock.
        rig.model.setVisible(true)
        #expect(rig.model.isPolling)
        await leoWaitUntil { rig.sleeper.pending == 1 }
        #expect(rig.sleepDurations == [.seconds(3)])

        // Hiding stops it; no sleeper is left behind.
        rig.model.setVisible(false)
        #expect(!rig.model.isPolling)
        await leoWaitUntil { rig.sleeper.pending == 0 }
        #expect(rig.sleeper.pending == 0)
        #expect(rig.sleepDurations == [.seconds(3)])
    }

    @Test func pollingStopsWhenTheAgentStopsWorking() async {
        let rig = LeoChangesRig(source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")]))
        await rig.model.open()
        rig.model.setVisible(true)
        rig.working.send(true)
        await leoWaitUntil { rig.sleeper.pending == 1 }

        rig.working.send(false)
        await leoWaitUntil { rig.sleeper.pending == 0 }

        #expect(rig.sleeper.pending == 0)
    }

    @Test func aPollWhoseStatusDidNotChangeDoesNotListOrDiff() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.setVisible(true)
        rig.working.send(true)
        await leoWaitUntil { rig.sleeper.pending == 1 }
        source.clearCalls()

        rig.sleeper.fire()
        await leoWaitUntil { rig.sleeper.pending == 1 && source.calls.contains(.probe(skipping: [])) }

        #expect(source.calls == [.probe(skipping: [])])
    }

    @Test func pollRefetchesOnlyChangedFiles() async {
        let source = source(
            [Fx.listed("a.swift"), Fx.listed("b.swift"), Fx.listed("c.swift")],
            loaded: [Fx.loaded("a.swift"), Fx.loaded("b.swift"), Fx.loaded("c.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.setVisible(true)
        rig.working.send(true)
        await leoWaitUntil { rig.sleeper.pending == 1 }
        source.clearCalls()
        // b grew by two lines; a and c are as they were.
        list(
            source, [Fx.listed("a.swift"), Fx.listed("b.swift", add: 3, del: 1), Fx.listed("c.swift")],
            probe: LeoChangesProbe(head: "h1", entries: ["b changed"]))
        source.update { $0.loaded["b.swift"] = Fx.loaded("b.swift", add: 3, del: 1) }

        rig.sleeper.fire()
        await leoWaitUntil { rig.sleeper.pending == 1 && source.diffCalls.count == 1 }

        #expect(source.diffCalls == [["b.swift"]])
        #expect(rig.model.files.first { $0.path == "b.swift" }?.additions == 3)
    }

    @Test func aHeadChangeRefetchesEverything() async {
        let source = source([Fx.listed("a.swift"), Fx.listed("b.swift")], loaded: [Fx.loaded("a.swift"), Fx.loaded("b.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.setVisible(true)
        rig.working.send(true)
        await leoWaitUntil { rig.sleeper.pending == 1 }
        source.clearCalls()
        source.update { $0.probe = LeoChangesProbe(head: "h2", entries: []) }

        rig.sleeper.fire()
        await leoWaitUntil { rig.sleeper.pending == 1 && source.diffCalls.count == 1 }

        #expect(source.diffCalls == [["a.swift", "b.swift"]])
    }

    @Test func aPollThatFailsKeepsPollingAndTheCache() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.setVisible(true)
        rig.working.send(true)
        await leoWaitUntil { rig.sleeper.pending == 1 }
        source.update { $0.failure = LeoGitError.command(.disconnected) }

        rig.sleeper.fire()
        await leoWaitUntil { rig.sleeper.pending == 1 && rig.model.isStale }

        #expect(rig.model.isStale)
        #expect(rig.model.files.map(\.path) == ["a.swift"])
    }

    // MARK: File navigation

    private func openedRig(_ paths: [String]) async -> LeoChangesRig {
        let source = source(paths.map { Fx.listed($0) }, loaded: paths.map { Fx.loaded($0) })
        let rig = LeoChangesRig(source)
        await rig.model.open()
        return rig
    }

    @Test func previousAndNextFileMoveTheSelectionInListOrder() async {
        let rig = await openedRig(["a.swift", "b.swift", "c.swift"])
        rig.model.selectedPath = "b.swift"

        rig.model.selectNextFile()
        #expect(rig.model.selectedPath == "c.swift")
        rig.model.selectPreviousFile()
        rig.model.selectPreviousFile()
        #expect(rig.model.selectedPath == "a.swift")
    }

    @Test func steppingPastTheEndsLeavesTheSelectionAlone() async {
        let rig = await openedRig(["a.swift", "b.swift"])
        rig.model.selectedPath = "a.swift"
        rig.model.selectPreviousFile()
        #expect(rig.model.selectedPath == "a.swift")
        rig.model.selectedPath = "b.swift"
        rig.model.selectNextFile()
        #expect(rig.model.selectedPath == "b.swift")
        #expect(rig.model.fileNavigation.next == nil)
    }

    @Test func selectPathSetsTheSelection() async {
        let rig = await openedRig(["a.swift", "b.swift"])
        rig.model.select(path: "b.swift")
        #expect(rig.model.selectedPath == "b.swift")
        #expect(rig.model.fileNavigation.previous == "a.swift")
    }

    @Test func fileOrderStopsAtTheListCap() async {
        let paths = (0..<(LeoChangesFileLimit.maxFiles + 5)).map { String(format: "f%04d.swift", $0) }
        let rig = await openedRig(paths)
        rig.model.selectedPath = paths[LeoChangesFileLimit.maxFiles - 1]

        #expect(rig.model.fileNavigation.paths.count == LeoChangesFileLimit.maxFiles)
        rig.model.selectNextFile()
        #expect(rig.model.selectedPath == paths[LeoChangesFileLimit.maxFiles - 1])
    }

    // MARK: Refresh keeps the view state

    @Test func refreshKeepsSelectionScrollAndExpanded() async {
        let source = source([Fx.listed("a.swift"), Fx.listed("b.swift")], loaded: [Fx.loaded("a.swift"), Fx.loaded("b.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.selectedPath = "b.swift"
        rig.model.scrollAnchor = LeoChangesScrollAnchor(path: "b.swift", line: 40)
        rig.model.expandedRegions = ["b.swift": [1, 30], "a.swift": [5]]
        list(source, [Fx.listed("a.swift", add: 2), Fx.listed("b.swift", add: 2), Fx.listed("c.swift")])

        await rig.model.refresh(.manual)

        #expect(rig.model.files.map(\.path) == ["a.swift", "b.swift", "c.swift"])
        #expect(rig.model.selectedPath == "b.swift")
        #expect(rig.model.scrollAnchor == LeoChangesScrollAnchor(path: "b.swift", line: 40))
        #expect(rig.model.expandedRegions == ["b.swift": [1, 30], "a.swift": [5]])
    }

    @Test func aRefreshShowsTheOldDiffUntilTheNewOneLands() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let gate = LeoDiffGate()
        let held = LeoGatedChangesSource(wrapping: source, gate: gate)
        let rig = LeoChangesRig(source) { $0.source = { held } }
        await rig.model.open()
        let before = rig.model.files

        // The list lands, the diffs are held back: the file keeps showing what it had.
        held.holdDiffs = true
        let refreshing = Task { await rig.model.refresh(.manual) }
        await leoWaitUntil { held.diffsHeld }

        #expect(rig.model.files.first?.state == .loaded)
        #expect(rig.model.files.first?.diff.hunks == before.first?.diff.hunks)

        await gate.open()
        await refreshing.value
    }

    @Test func aSelectionOnAFileThatLeftTheSetIsDropped() async {
        let source = source([Fx.listed("a.swift"), Fx.listed("b.swift")], loaded: [Fx.loaded("a.swift"), Fx.loaded("b.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.selectedPath = "b.swift"
        rig.model.expandedRegions = ["b.swift": [1]]
        list(source, [Fx.listed("a.swift")])

        await rig.model.refresh(.manual)

        #expect(rig.model.selectedPath == nil)
        #expect(rig.model.expandedRegions["b.swift"] == nil)
    }

    @Test func offlineRefreshFailsQuietlyKeepsCache() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        let cached = rig.model.changeSet
        source.update { $0.failure = LeoGitError.command(.disconnected) }

        await rig.model.refresh(.manual)

        #expect(rig.model.phase == .ready)
        #expect(rig.model.changeSet == cached)
        #expect(rig.model.isStale)

        source.update { $0.failure = nil }
        await rig.model.refresh(.manual)
        #expect(!rig.model.isStale)
    }

    @Test func aMachineWithNoRunnerYetIsStaleNotFailed() async {
        let rig = LeoChangesRig(source([Fx.listed("a.swift")])) { $0.source = { nil } }

        await rig.model.open()

        #expect(rig.model.phase == .idle)
        #expect(rig.model.isStale)
    }

    @Test func aFirstLoadThatFailsShowsTheErrorAndARetryRecovers() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        source.update { $0.failure = LeoGitError.failed(status: 128, stderr: "fatal: bad revision") }
        let rig = LeoChangesRig(source)

        await rig.model.open()
        if case .failed(let message) = rig.model.phase { #expect(message.contains("bad revision")) } else { Issue.record("expected .failed") }

        source.update { $0.failure = nil }
        await rig.model.refresh(.manual)
        #expect(rig.model.phase == .ready)
    }

    // MARK: Scope and whitespace

    @Test func switchingScopeListsThatScopeAndKeepsWhatItCanOfTheView() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        source.update { $0.lists[.uncommitted] = Fx.set([Fx.listed("a.swift")], scope: .uncommitted) }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.selectedPath = "a.swift"

        await rig.model.setScope(.uncommitted)

        #expect(rig.model.scope == .uncommitted)
        #expect(rig.model.changeSet?.scope == .uncommitted)
        #expect(rig.model.selectedPath == "a.swift")
        #expect(source.calls.contains(.list(.uncommitted)))
    }

    // MARK: Viewed

    @Test func viewedShowsOnlyWhileTheContentMatches() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift", newBlob: "1111111")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.toggleViewed("a.swift")
        #expect(rig.model.isViewed("a.swift"))

        source.update { $0.loaded["a.swift"] = Fx.loaded("a.swift", newBlob: "2222222") }
        await rig.model.refresh(.manual)
        #expect(!rig.model.isViewed("a.swift"))

        // Marks are not pruned (another window may still show the old content), so going back to
        // the content that was viewed counts as viewed again.
        source.update { $0.loaded["a.swift"] = Fx.loaded("a.swift", newBlob: "1111111") }
        await rig.model.refresh(.manual)
        #expect(rig.model.isViewed("a.swift"))
    }

    @Test func viewedSurvivesARefreshThatChangesNothing() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift", newBlob: "1111111")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.toggleViewed("a.swift")

        await rig.model.refresh(.manual)

        #expect(rig.model.isViewed("a.swift"))
    }

    @Test func togglingViewedTwiceUnmarks() async {
        let rig = LeoChangesRig(source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")]))
        await rig.model.open()

        rig.model.toggleViewed("a.swift")
        rig.model.toggleViewed("a.swift")

        #expect(!rig.model.isViewed("a.swift"))
    }

    @Test func binaryViewedKeyIsPathAndSize() async {
        let binary = Fx.loaded("img.png", binary: true, newBlob: "aaaaaaa")
        let source = source([Fx.listed("img.png", binary: true)], loaded: [binary])
        source.update { $0.binarySizes["img.png"] = 14_000 }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.toggleViewed("img.png")
        #expect(rig.model.isViewed("img.png"))

        // New bytes of the same size: git's blob changed, the key (path + size) did not.
        source.update { $0.loaded["img.png"] = Fx.loaded("img.png", binary: true, newBlob: "bbbbbbb") }
        await rig.model.refresh(.manual)
        #expect(rig.model.isViewed("img.png"))

        // A different size clears it.
        source.update { $0.binarySizes["img.png"] = 15_000 }
        await rig.model.refresh(.manual)
        #expect(!rig.model.isViewed("img.png"))
    }

    // MARK: Comments and drafts

    @Test func commentsAreOnlyAllowedOnLinesTheDiffShows() async {
        let rig = LeoChangesRig(source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift", old: ["a", "b", "c"], new: ["a", "B", "c"])]))
        await rig.model.open()

        let ok = rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        let outside = rig.model.addComment(path: "a.swift", side: .new, line: 99, body: "nope")
        let unknownFile = rig.model.addComment(path: "zzz.swift", side: .new, line: 1, body: "nope")

        #expect(ok?.lineText == "B")
        #expect(ok?.contextBefore == ["a"])
        #expect(outside == nil)
        #expect(unknownFile == nil)
        #expect(rig.model.draft.comments.count == 1)
    }

    @Test func aCommentIsNotAcceptedOnAFileWhoseDiffIsNotLoaded() async {
        let large = LeoChangedFile(diff: Fx.diff("big.swift").withoutHunks, state: .large, additions: 9_000, deletions: 0)
        let rig = LeoChangesRig(source([large]))
        await rig.model.open()

        #expect(rig.model.addComment(path: "big.swift", side: .new, line: 1, body: "x") == nil)
    }

    @Test func refreshReanchorsCommentsAndMarksDeletedLinesOutdated() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift", old: ["a", "b", "c"], new: ["a", "B", "c"])])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")

        // Ten lines were added above: the comment moves with its line.
        let moved = (0..<10).map { "x\($0)" }
        source.update { $0.loaded["a.swift"] = Fx.loaded("a.swift", old: moved + ["a", "b", "c"], new: moved + ["a", "B", "c"]) }
        await rig.model.refresh(.manual)
        #expect(rig.model.draft.comments.first?.line == 12)
        #expect(rig.model.draft.comments.first?.isOutdated == false)

        // The line is reverted: nothing to anchor to any more.
        source.update { $0.loaded["a.swift"] = Fx.loaded("a.swift", old: ["a", "b", "c"], new: ["a", "b", "c", "d"]) }
        await rig.model.refresh(.manual)
        #expect(rig.model.draft.comments.first?.isOutdated == true)
        #expect(rig.model.draft.comments.count == 1)
    }

    @Test func aCommentOnAFileThatLeftTheSetIsKeptAsOutdated() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        list(source, [])

        await rig.model.refresh(.manual)

        #expect(rig.model.draft.comments.count == 1)
        #expect(rig.model.draft.comments.first?.isOutdated == true)
    }

    @Test func aFailedRefreshDoesNotOutdateComments() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        source.update { $0.failure = LeoGitError.command(.disconnected) }

        await rig.model.refresh(.manual)

        #expect(rig.model.draft.comments.first?.isOutdated == false)
    }

    @Test func draftsPersistAndAreRestoredByANewModel() async throws {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        rig.model.setNote("overall")

        let reopened = rig.makeReopenedModel()

        #expect(reopened.draft.comments.map(\.body) == ["why?"])
        #expect(reopened.draft.note == "overall")
    }

    @Test func removingTheLastCommentAndNoteDeletesTheDraftFile() async throws {
        let rig = LeoChangesRig(source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")]))
        await rig.model.open()
        let comment = try #require(rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?"))

        rig.model.removeComment(comment.id)

        #expect(rig.model.draft.isEmpty)
        #expect(rig.makeReopenedModel().draft.isEmpty)
    }

    @Test func discardDraftsClearsCommentsNoteAndQueue() async {
        let rig = LeoChangesRig(source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")]))
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        rig.model.setNote("overall")

        rig.model.discardDrafts()

        #expect(rig.model.draft.isEmpty)
        #expect(rig.makeReopenedModel().draft.isEmpty)
    }

    @Test func aSentReviewClearsOnlyWhatWasSent() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "first")
        let gate = LeoDiffGate()
        rig.sendGate = gate

        let sending = Task { await rig.model.sendReview() }
        await leoWaitUntil { rig.sentTexts.count == 1 }
        // A comment typed while the send is in flight is not part of it.
        let late = rig.model.addComment(path: "a.swift", side: .old, line: 2, body: "late")
        await gate.open()
        await sending.value

        #expect(late != nil)
        #expect(rig.sentTexts.first?.contains("first") == true && rig.sentTexts.first?.contains("late") == false)
        #expect(rig.model.draft.comments.map(\.body) == ["late"])
    }

    @Test func aQueuedReviewSurvivesRestartAndSendsOnConnect() async {
        let source = source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")])
        let rig = LeoChangesRig(source)
        rig.connection.send(false)
        rig.sendResults = [.unreachable(rig.target, text: "t")]
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        await rig.model.sendReview()
        #expect(rig.model.sendStatus == .queued)
        #expect(rig.model.draft.queued)
        rig.model.stop()  // the app quits

        let restarted = rig.makeReopenedModel()
        await restarted.open()
        #expect(restarted.sendStatus == .queued)
        rig.connection.send(true)
        await leoWaitUntil { restarted.sendStatus == .sent(agent: "alfred") }

        #expect(restarted.draft.isEmpty)
        #expect(rig.sentTexts.count == 2)
    }

    @Test func aCorruptDraftFileSurfacesAnIssueAndStartsEmpty() async throws {
        let rig = LeoChangesRig(source([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift")]))
        await rig.model.open()
        rig.model.addComment(path: "a.swift", side: .new, line: 2, body: "why?")
        let store = LeoReviewDraftStore(directory: rig.directory)
        try Data("garbage".utf8).write(to: store.url(host: "local", agent: "alfred"))

        let reopened = rig.makeReopenedModel()

        #expect(reopened.draft.isEmpty)
        #expect(reopened.draftIssue != nil)
    }
}

/// Wraps a fake source and holds its diffs back until the gate opens, once asked to.
final class LeoGatedChangesSource: LeoChangesSource, @unchecked Sendable {
    private let base: LeoFakeChangesSource
    private let gate: LeoDiffGate
    private let lock = NSLock()
    private var _hold = false
    private var _held = false
    var holdDiffs: Bool {
        get { lock.withLock { _hold } }
        set { lock.withLock { _hold = newValue } }
    }
    var diffsHeld: Bool { lock.withLock { _held } }

    init(wrapping base: LeoFakeChangesSource, gate: LeoDiffGate) {
        self.base = base
        self.gate = gate
    }

    func repositoryRoot() async throws -> String? { try await base.repositoryRoot() }
    func workspacePrefix() async throws -> String { try await base.workspacePrefix() }
    func probe(skipping: Set<String>) async throws -> LeoChangesProbe { try await base.probe(skipping: skipping) }
    func changeList(_ scope: LeoDiffScope, hideWhitespace: Bool) async throws -> LeoChangeSet {
        try await base.changeList(scope, hideWhitespace: hideWhitespace)
    }
    func fileDiffs(_ files: [LeoChangedFile], in set: LeoChangeSet, hideWhitespace: Bool, includeLarge: Bool) async throws -> [LeoChangedFile] {
        if holdDiffs {
            lock.withLock { _held = true }
            await gate.wait()
        }
        return try await base.fileDiffs(files, in: set, hideWhitespace: hideWhitespace, includeLarge: includeLarge)
    }
    func binarySize(of path: String) async -> UInt64? { await base.binarySize(of: path) }
    func commits(from mergeBase: String) async throws -> [LeoGitCommit] { try await base.commits(from: mergeBase) }
    func localBranches() async throws -> [String] { try await base.localBranches() }
    func setBase(_ ref: String) async throws { try await base.setBase(ref) }
}
