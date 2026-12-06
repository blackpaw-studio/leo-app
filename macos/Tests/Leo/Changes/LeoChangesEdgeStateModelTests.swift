import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The edge states on the live model: offline (from the machine's real connection state), the
/// empty states, progress while diffs arrive, the 1,000-file cut, and untracked rows.
@MainActor
struct LeoChangesEdgeStateModelTests {
    private typealias Fx = LeoChangesFixtures
    private static let machine = "This Mac"

    private func opened(
        _ files: [LeoChangedFile] = [Fx.listed("a.swift")], loaded: [LeoChangedFile] = [Fx.loaded("a.swift")],
        configure: (inout LeoChangesDependencies) -> Void = { _ in }
    ) async -> LeoChangesRig {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set(files)
            for file in loaded { state.loaded[file.path] = file }
        }
        let rig = LeoChangesRig(source, configure: configure)
        await rig.model.open()
        return rig
    }

    // MARK: Remote disconnect

    @Test func aDisconnectedMachineIsOfflineWithoutAnyRefreshFailing() async {
        let rig = await opened()
        #expect(!rig.model.isOffline)

        rig.connection.send(false)
        await leoWaitUntil { rig.model.isOffline }

        #expect(rig.model.isOffline)
        #expect(!rig.model.isStale, "nothing failed: the connection feed said so")
        #expect(rig.model.files.map(\.path) == ["a.swift"], "the cache stays")
    }

    @Test func reconnectingRefreshesAndClearsOffline() async {
        let rig = await opened()
        rig.connection.send(false)
        await leoWaitUntil { rig.model.isOffline }
        rig.source.clearCalls()

        rig.connection.send(true)
        await rig.model.settle()

        #expect(!rig.model.isOffline)
        #expect(rig.source.listCalls == 1, "back online: the list is read again")
    }

    @Test func aTransportFailureWhileConnectedStillMeansOffline() async {
        let rig = await opened()
        rig.source.update { $0.failure = LeoGitError.command(.timedOut) }

        await rig.model.refresh(.manual)

        #expect(rig.model.isStale)
        #expect(rig.model.isOffline)
    }

    @Test func offlineDisablesCommitAndNamesTheMachine() async {
        let git = LeoUncommittedRowsTests.source(["a.txt": .staged], files: [("a.txt", LeoUncommittedRowsTests.head, LeoUncommittedRowsTests.worktree)])
        let rig = await LeoChangesRig.uncommitted(git)
        rig.model.git.summary = "Fix"
        #expect(rig.model.git.commitDisabledReason == nil)

        rig.connection.send(false)
        await leoWaitUntil { rig.model.isOffline }

        #expect(rig.model.git.commitDisabledReason == LeoHunkActions.offlineReason(Self.machine))
        await rig.model.git.commit()
        #expect(git.calls.isEmpty, "nothing is sent to a machine that can't be reached")
    }

    @Test func offlineBannerReadsTheCacheAge() async {
        let clock = LeoTestClock(Date(timeIntervalSince1970: 4 * 60))
        let rig = await opened { $0.now = { clock.now } }
        rig.connection.send(false)
        await leoWaitUntil { rig.model.isOffline }

        // The fixture's change set was captured at the epoch; the clock is four minutes on.
        #expect(rig.model.offlineBanner?.title == "Can't reach \(Self.machine).")
        #expect(rig.model.offlineBanner?.detail.hasPrefix("Showing changes as of 4 min ago.") == true)
        #expect(rig.model.cachedSubtitle == "as of 4 min ago \u{00B7} cached")
        rig.connection.send(true)
        await rig.model.settle()
        #expect(rig.model.offlineBanner == nil)
        #expect(rig.model.cachedSubtitle == nil)
    }

    // MARK: Empty states

    @Test func gitMissingNamesTheMachineAndIsNotTheNotARepositoryState() async {
        let source = LeoFakeChangesSource { $0.failure = LeoGitError.gitMissing }
        let rig = LeoChangesRig(source)

        await rig.model.open()

        #expect(rig.model.phase == .unavailable("git 2.23 or later is needed on \(Self.machine)"))
    }

    @Test func aFolderGitRefusesIsNotARepository() async {
        let source = LeoFakeChangesSource { $0.failure = LeoGitError.unsafeRepository }
        let rig = LeoChangesRig(source)

        await rig.model.open()

        #expect(rig.model.phase == .notRepository)
    }

    @Test func anAgentWithoutAWorkspaceSaysSoInsteadOfLoadingForever() async {
        let rig = LeoChangesRig(LeoFakeChangesSource()) { dependencies in
            dependencies.source = { nil }
            dependencies.hasWorkspace = { false }
        }

        await rig.model.open()

        #expect(rig.model.phase == .noWorkspace)
        #expect(!rig.model.isStale)
    }

    // MARK: Loading

    @Test func progressCountsFilesWhoseDiffsHaveArrived() async {
        let files = (0..<3).map { Fx.listed("f\($0).swift") }
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set(files)
            for file in files { state.loaded[file.path] = Fx.loaded(file.path) }
        }
        let gate = LeoDiffGate()
        source.update { $0.diffGate = gate; $0.gateAfterCalls = 1 }
        let rig = LeoChangesRig(source) { $0.batchFiles = 1 }

        let opening = Task { await rig.model.open() }
        await leoWaitUntil { rig.model.loadProgress == LeoChangesLoadProgress(done: 1, total: 3) }

        #expect(rig.model.loadProgress == LeoChangesLoadProgress(done: 1, total: 3))
        #expect(rig.model.files.map(\.state) == [.loaded, .listed, .listed])
        await gate.open()
        await opening.value
        #expect(rig.model.loadProgress == nil, "nothing to wait for once every diff is in")
    }

    // MARK: More than 1,000 files

    @Test func theListShowsTheFirstThousandAndTheScopeLineCountsAll() async {
        let files = (0..<1_037).map { Fx.listed(String(format: "f%04d.swift", $0)) }
        let rig = await opened(files, loaded: [])

        #expect(rig.model.visibleFiles.count == 1_000)
        #expect(rig.model.hiddenFileCount == 37)
        #expect(rig.model.totals.fileCount == 1_037)
        #expect(LeoChangesRowModel.rows(for: rig.model).count == 1_000)
    }

    // MARK: Untracked

    @Test func anUntrackedFileShowsAQuestionMarkNotAnA() async {
        let git = LeoUncommittedRowsTests.source(
            ["new.txt": .unstaged, "old.txt": .unstaged],
            files: [("new.txt", "", "x\n"), ("old.txt", LeoUncommittedRowsTests.head, LeoUncommittedRowsTests.worktree)], untracked: ["new.txt"])
        let rig = await LeoChangesRig.uncommitted(git)

        let letters = Dictionary(uniqueKeysWithValues: LeoChangesRowModel.rows(for: rig.model).map { ($0.name, $0.statusLetter) })

        #expect(letters["new.txt"] == "?")
        #expect(letters["old.txt"] == "M")
    }

    // MARK: File deleted under you

    @Test func aCommentOnAFileTheAgentDeletedIsKeptAndSentWithItsQuotedCode() async throws {
        let rig = await opened([Fx.listed("a.swift")], loaded: [Fx.loaded("a.swift", old: ["a", "b", "c"], new: ["a", "B", "c"])])
        let comment = try #require(rig.model.addComment(path: "a.swift", side: .old, line: 2, body: "why remove this?"))
        // The agent deletes the file: it is now a deletion with every line removed.
        let deleted = Fx.loaded("a.swift", old: ["a", "b", "c"], new: [], add: 0, del: 3, status: .deleted)
        rig.source.update { state in
            state.lists[.allChanges] = Fx.set([Fx.listed("a.swift", add: 0, del: 3, status: .deleted)])
            state.loaded["a.swift"] = deleted
        }

        await rig.model.refresh(.manual)
        await rig.model.sendReview()

        #expect(rig.model.files.first?.diff.status == .deleted)
        #expect(rig.sentTexts.count == 1)
        #expect(rig.sentTexts.first?.contains("why remove this?") == true)
        #expect(rig.sentTexts.first?.contains("  b\n") == true, "the quoted code travels with the comment: \(comment.lineText)")
    }
}

/// A clock a test moves by hand.
final class LeoTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ start: Date) { value = start }
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value = value.addingTimeInterval(seconds) } }
}
