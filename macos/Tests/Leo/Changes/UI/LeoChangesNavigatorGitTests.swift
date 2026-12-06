import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The navigator in Uncommitted: the Changes header's checkbox and Stage All, tri-state rows with
/// Discard on the selected one, and the commit form in place of the footer.
@MainActor
@Suite(.serialized)
struct LeoChangesNavigatorGitTests {
    static let head = LeoUncommittedRowsTests.head
    static let worktree = LeoUncommittedRowsTests.worktree

    @MainActor
    final class Shown {
        let rig: LeoChangesRig
        let git: LeoFakeGitSource
        let navigator: LeoChangesNavigatorViewController
        let window: NSWindow
        var prompts: [LeoChangesGitController.DiscardPrompt] = []
        var answer = false
        var failures: [String] = []

        init(rig: LeoChangesRig, git: LeoFakeGitSource) {
            self.rig = rig
            self.git = git
            var confirm: (LeoChangesGitController.DiscardPrompt) async -> Bool = { _ in false }
            var present: (String) -> Void = { _ in }
            navigator = LeoChangesNavigatorViewController(
                model: rig.model, confirmDiscard: { prompt, _ in await confirm(prompt) }, presentCommitFailure: { output, _ in present(output) })
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = navigator.view
            confirm = { [unowned self] prompt in
                prompts.append(prompt)
                return answer
            }
            present = { [unowned self] in failures.append($0) }
            navigator.sync()
            navigator.view.layoutSubtreeIfNeeded()
        }

        func close() {
            window.contentView = nil
            window.close()
        }

        /// Lets the navigator's main-queue sinks run after a model change.
        func synced() async {
            await rig.model.settle()
            await Task.yield()
            navigator.sync()
            navigator.view.layoutSubtreeIfNeeded()
        }
    }

    static func shown(
        _ stages: [String: LeoFileStageState], head: LeoChangeHeadState = .branch("feat/reopen-tab"),
        configure: @escaping (inout LeoChangesDependencies) -> Void = { _ in }
    ) async -> Shown {
        let files = stages.keys.sorted().map { ($0, Self.head, Self.worktree) }
        let inner = LeoFakeChangesSource {
            $0.probe = LeoGitFixtures.probe(stages)
            $0.lists[.uncommitted] = LeoGitFixtures.uncommitted(files, head: head)
            let set = LeoGitFixtures.uncommitted(files, head: head)
            $0.lists[.allChanges] = LeoChangeSet(
                scope: .allChanges, base: "main", mergeBase: "m1", head: head, files: set.files, capturedAt: set.capturedAt)
            for file in LeoGitFixtures.uncommitted(files).files { $0.loaded[file.path] = file }
        }
        let git = LeoFakeGitSource(inner)
        return Shown(rig: await LeoChangesRig.uncommitted(git, configure: configure), git: git)
    }

    @Test func theHeaderAndRowsShowHowMuchIsStaged() async {
        let shown = await Self.shown(["a.txt": .staged, "b.txt": .partly, "c.txt": .unstaged])
        defer { shown.close() }

        #expect(shown.navigator.stagingState == .mixed)
        #expect(shown.navigator.rowStageStates == [.on, .mixed, .off])

        await shown.rig.model.setScope(.allChanges)
        await shown.synced()
        #expect(shown.navigator.stagingState == nil, "the Changes header is Uncommitted's")
        #expect(shown.navigator.rowStageStates == [nil, nil, nil], "the Viewed circle is back")
    }

    @Test func theHeaderCheckboxUnstagesEverythingOnceAllIsStaged() async {
        let shown = await Self.shown(["a.txt": .staged, "b.txt": .staged])
        defer { shown.close() }
        #expect(shown.navigator.stagingState == .on)

        await shown.navigator.toggleStaging()

        #expect(shown.git.calls == [.unstageFiles(["a.txt", "b.txt"])])
    }

    @Test func theHeaderSaysHowManyFilesCantBeStaged() async {
        let shown = await Self.shown(["bad\u{FFFD}.txt": .unstaged, "a.txt": .staged])
        defer { shown.close() }

        #expect(shown.navigator.stagingState == .on)
        #expect(shown.navigator.stagingNote == "1 file can\u{2019}t be staged from Leo")
    }

    @Test func theHeaderCheckboxStagesEverythingWhileAnyIsLeft() async {
        let shown = await Self.shown(["a.txt": .staged, "b.txt": .unstaged])
        defer { shown.close() }

        await shown.navigator.toggleStaging()

        #expect(shown.git.calls == [.stageFiles(["b.txt"])])
    }

    @Test func onlyTheSelectedRowOffersDiscardAndItAsksFirst() async {
        let shown = await Self.shown(["a.txt": .unstaged, "b.txt": .unstaged])
        defer { shown.close() }
        #expect(shown.navigator.rowsOfferingDiscard.isEmpty)

        shown.navigator.selectRow(1)
        await shown.synced()
        #expect(shown.navigator.rowsOfferingDiscard == [1])

        await shown.navigator.discard(row: 1)
        #expect(shown.prompts.map(\.title) == ["Discard changes to b.txt?"])
        #expect(shown.git.calls.isEmpty, "Cancel discards nothing")

        shown.answer = true
        await shown.navigator.discard(row: 1)
        #expect(shown.git.calls == [.discard("b.txt", oldPath: nil)])
    }

    @Test func aRowWithUnsavedEditsHasItsDiscardDisabledWithTheReason() async {
        let shown = await Self.shown(["a.txt": .unstaged, "b.txt": .unstaged]) { $0.isDirty = { $0.path.hasSuffix("/b.txt") } }
        defer { shown.close() }
        shown.navigator.selectRow(0)
        await shown.synced()
        #expect(shown.navigator.discardButton(row: 0)?.isEnabled == true, "a saved file can be discarded")

        shown.navigator.selectRow(1)
        await shown.synced()
        #expect(shown.navigator.discardButton(row: 1)?.isEnabled == false)
        #expect(shown.navigator.discardButton(row: 1)?.toolTip == LeoHunkActions.saveOrUndoFirstReason)
        await shown.navigator.discard(row: 1)
        #expect(shown.prompts.isEmpty && shown.git.calls.isEmpty)
    }

    @Test func theCommitFormReplacesTheFooterInUncommitted() async {
        let shown = await Self.shown(["a.txt": .staged, "b.txt": .unstaged])
        defer { shown.close() }

        #expect(shown.navigator.commitForm?.scopeText == "Commits 1 file to feat/reopen-tab")
        #expect(shown.navigator.footerText == nil)

        await shown.rig.model.setScope(.allChanges)
        await shown.synced()
        #expect(shown.navigator.commitForm == nil)
    }

    @Test func typingASummaryLeavesTheFileListAlone() async {
        let shown = await Self.shown(["a.txt": .staged, "b.txt": .unstaged])
        defer { shown.close() }
        let reloads = shown.navigator.tableReloads

        shown.rig.model.git.summary = "Skip missing files"
        await shown.synced()

        #expect(shown.navigator.tableReloads == reloads)
        #expect(shown.navigator.commitForm?.commitButton.isEnabled == true, "the form still follows the summary")
    }

    @Test func aDetachedHeadDisablesCommitAndSaysWhy() async {
        let shown = await Self.shown(["a.txt": .staged], head: .detached("abc1234"))
        defer { shown.close() }
        shown.rig.model.git.summary = "Skip missing files"
        await shown.synced()

        let button = shown.navigator.commitForm?.commitButton
        #expect(button?.isEnabled == false)
        #expect(button?.toolTip == LeoCommitForm.detachedReason)
    }

    @Test func aRefusedCommitShowsTheHookOutput() async {
        let shown = await Self.shown(["a.txt": .staged])
        defer { shown.close() }
        shown.git.update { $0.nextFailure = LeoGitError.commitFailed(status: 1, output: "lint: 3 problems") }
        shown.rig.model.git.summary = "Skip missing files"

        await shown.navigator.commitClickedInForm()
        await shown.synced()

        #expect(shown.failures == ["lint: 3 problems"])
        #expect(shown.rig.model.git.commitFailure == nil, "shown once, then dismissed")
        #expect(shown.rig.model.git.summary == "Skip missing files", "the message stays for another try")
    }
}
