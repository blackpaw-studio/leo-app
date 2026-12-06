import AppKit
import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The edge states as they read on screen: file rows with no diff, the list's limit, the empty
/// states, the offline strip, and the header polish that came out of real captures.
@MainActor
struct LeoChangesEdgeStateViewTests {
    private typealias Fx = LeoChangesFixtures

    private func navigator(
        _ files: [LeoChangedFile] = [Fx.listed("a.swift")], loaded: Bool = true, configure: (inout LeoChangesDependencies) -> Void = { _ in }
    ) async -> (LeoChangesNavigatorViewController, LeoChangesRig) {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set(files)
            if loaded { for file in files { state.loaded[file.path] = Fx.loaded(file.path) } }
        }
        let rig = LeoChangesRig(source, configure: configure)
        await rig.model.open()
        let navigator = LeoChangesNavigatorViewController(model: rig.model)
        navigator.loadViewIfNeeded()
        navigator.sync()
        return (navigator, rig)
    }

    // MARK: Navigator

    @Test func aChangeSetPastTheLimitSaysHowManyAreLeftOffAndOffersShowAll() async {
        let files = (0..<1_037).map { Fx.listed(String(format: "f%04d.swift", $0)) }
        let (navigator, _) = await navigator(files, loaded: false)

        #expect(navigator.moreText == "and 37 more \u{00B7} Show All")
        #expect(navigator.rowTitles.count == 1_000)
    }

    @Test func aShortListHasNoMoreLine() async {
        let (navigator, _) = await navigator()
        #expect(navigator.moreText == nil)
    }

    @Test func notARepositoryReadsAsTheSpecSaysAndGitTooOldNamesTheMachine() async {
        let none = LeoFakeChangesSource { $0.root = nil }
        let rig = LeoChangesRig(none)
        await rig.model.open()
        let notRepo = LeoChangesNavigatorViewController(model: rig.model)
        notRepo.loadViewIfNeeded()
        #expect(notRepo.emptyMessage == "Not a git repository")

        let old = LeoFakeChangesSource { $0.failure = LeoGitError.gitTooOld(LeoGitVersion(2, 20, 0)) }
        let oldRig = LeoChangesRig(old)
        await oldRig.model.open()
        let tooOld = LeoChangesNavigatorViewController(model: oldRig.model)
        tooOld.loadViewIfNeeded()
        #expect(tooOld.emptyMessage == "git 2.23 or later is needed on This Mac")
    }

    @Test func noWorkspaceReadsAsTheBrowserDoes() async {
        let rig = LeoChangesRig(LeoFakeChangesSource()) { $0.source = { nil }; $0.hasWorkspace = { false } }
        await rig.model.open()
        let navigator = LeoChangesNavigatorViewController(model: rig.model)
        navigator.loadViewIfNeeded()
        #expect(navigator.emptyMessage == "This agent hasn't reported a workspace.")
    }

    @Test func theScopeCardReadsCachedWhileOffline() async {
        let clock = LeoTestClock(Date(timeIntervalSince1970: 4 * 60))
        let (navigator, rig) = await navigator { $0.now = { clock.now } }
        #expect(navigator.scopeSubtitle != "as of 4 min ago \u{00B7} cached")

        rig.connection.send(false)
        await leoWaitUntil { rig.model.isOffline }
        #expect(navigator.scopeCachedSubtitle == "as of 4 min ago \u{00B7} cached")
    }

    @Test func theUncommittedCardNamesTheBranchAndTheCount() {
        let set = LeoChangeSet(
            scope: .uncommitted, base: "main", mergeBase: nil, head: .branch("feat/reopen-tab"),
            files: [Fx.listed("a"), Fx.listed("b"), Fx.listed("c")], capturedAt: Date(timeIntervalSince1970: 0))
        #expect(LeoScopeCardModel(scope: .uncommitted, set: set).subtitle == "feat/reopen-tab \u{00B7} 3 files")
        #expect(LeoScopeCardModel(scope: .uncommitted, set: nil).subtitle == "Staged and unstaged")
    }

    // MARK: Rows with no diff

    @Test func aBinaryRowSaysBothSizes() {
        let file = Fx.loaded("img.png", binary: true)
        let sizes = LeoBinarySizes(old: 12_288, new: 14_336)
        #expect(LeoDiffLoader.message(for: file, sizes: sizes) == "Binary file changed (12 KB \u{2192} 14 KB)")
    }

    @Test func aLargeFileOffersLoadAnywayAndOpenAndTheLoadWorks() async {
        let large = LeoChangedFile(diff: Fx.diff("big.txt").withoutHunks, state: .large, additions: 9_000, deletions: 0)
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set([large])
            state.loaded["big.txt"] = Fx.loaded("big.txt")
        }
        let rig = LeoDiffViewRig(source: source)
        defer { Task { await rig.close() } }
        await rig.changes.model.open()
        await rig.controller.load(path: "big.txt")

        #expect(rig.controller.messageText == "Large diff")
        #expect(rig.controller.messageActionButtons == ["Load anyway", "Open"])

        rig.controller.pressMessageAction("Load anyway")
        await rig.changes.model.settle()
        await leoWaitUntil { rig.changes.model.files.first?.state == .loaded }
        #expect(rig.changes.model.files.first?.state == .loaded)
        #expect(rig.changes.source.calls.contains(.diffs(["big.txt"], includeLarge: true)))
    }

    @Test func aFileWhoseDiffHasntArrivedShowsTheSkeletonWithProgress() async {
        let files = (0..<3).map { Fx.listed("f\($0).swift") }
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set(files)
            for file in files { state.loaded[file.path] = Fx.loaded(file.path) }
        }
        let gate = LeoDiffGate()
        source.update { $0.diffGate = gate; $0.gateAfterCalls = 1 }
        let rig = LeoDiffViewRig(source: source, changesConfigure: { $0.batchFiles = 1 })
        defer { Task { await rig.close() } }
        let opening = Task { await rig.changes.model.open() }
        await leoWaitUntil { rig.changes.model.loadProgress == LeoChangesLoadProgress(done: 1, total: 3) }

        await rig.controller.load(path: "f2.swift")

        #expect(rig.controller.isShowingSkeleton)
        #expect(rig.controller.loadingTitle == "Reading the diff\u{2026}")
        #expect(rig.controller.loadingCount == "1 of 3 files")
        await gate.open()
        await opening.value
    }

    // MARK: Header

    @Test func aRenameHeaderReadsOldArrowNew() {
        let header = LeoDiffFileHeaderView()
        header.show(path: "macos/New.swift", oldPath: "macos/Old.swift", additions: 1, deletions: 1)
        #expect(header.titleText == "macos/Old.swift \u{2192} macos/New.swift")
        header.show(path: "macos/New.swift", additions: 1, deletions: 1)
        #expect(header.titleText == "macos/New.swift")
    }

    @Test func aHunkHeaderNamesTheDeclarationNotTheBareName() {
        #expect(LeoDiffSymbols.signature(ofLine: "    func close(_ id: LeoEditorTab.ID) {") == "func close(_ id: LeoEditorTab.ID)")
        #expect(LeoDiffSymbols.signature(ofLine: "  @MainActor final class Tabs: ObservableObject {  ") == "@MainActor final class Tabs: ObservableObject")
        #expect(LeoDiffSymbols.signature(ofLine: "func  spaced(\t_ a: Int)   -> Int  {") == "func spaced(_ a: Int) -> Int")
    }

    // MARK: Re-checking keeps what was shown

    @Test func aHeaderRebuiltForANewIndexKeepsItsChipUntilTheNewOneIsKnown() async {
        let hunks = LeoDiffFixtures.hunks(old: LeoDiffFixtures.old, new: LeoDiffFixtures.new)
        let previous = LeoDiffOrigins(mode: .uncommitted, hunks: hunks) { _ in nil }
        previous.headerBecameVisible(0)
        #expect(previous.chips[0] == .uncommitted)

        let rebuilt = LeoDiffOrigins(mode: .stage(head: "", index: "", worktree: ""), hunks: hunks) { _ in nil }
        rebuilt.seed(chips: previous.chips)

        #expect(rebuilt.chips[0] == .uncommitted, "nothing is blank while the new state is worked out")
        #expect(rebuilt.actionKind(of: 0, scope: .uncommitted) == .uncommitted(nil), "but Revert waits for it")
    }

    @Test func aReadThatFailedThisTimeKeepsWhatWasKnown() {
        let fresh = LeoDiffLoader.GitTexts(old: "o", head: nil, index: nil)
        let kept = fresh.keepingKnown(head: "known head", index: "known index")
        #expect(kept == LeoDiffLoader.GitTexts(old: "o", head: "known head", index: "known index"))
        let read = LeoDiffLoader.GitTexts(old: "o", head: "new head", index: "new index")
        #expect(read.keepingKnown(head: "known head", index: "known index") == read)
    }
}
