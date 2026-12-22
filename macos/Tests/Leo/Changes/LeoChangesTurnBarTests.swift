import AppKit
import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The bar over a turn's diff, in the host that shows it.
@MainActor
@Suite(.serialized)
struct LeoChangesTurnBarTests {
    @MainActor
    final class Shown {
        let rig: LeoTurnRig
        let host: LeoChangesDiffHostViewController
        private let window: NSWindow
        var prompts: [LeoTurnUndoPrompt] = []
        var notices: [LeoTurnChangeNotice] = []
        var confirms = true
        var choosesRedo = false

        init(_ turns: [LeoTurnSnapshot]) async {
            let rig = LeoTurnRig(turns: turns)
            self.rig = rig
            var confirm: (LeoTurnUndoPrompt) -> Bool = { _ in false }
            var report: (LeoTurnChangeNotice) -> Bool = { _ in false }
            let dependencies = LeoDiffViewDependencies(
                model: rig.model, texts: { nil },
                documents: .store(LeoEditorDocumentStore(), makeAccess: { _ in LeoFileAccessor.local() }))
            host = LeoChangesDiffHostViewController(
                dependencies: dependencies,
                turnPresenter: LeoTurnUndoPresenter(confirm: { prompt, _ in confirm(prompt) }, report: { notice, _ in report(notice) }))
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host.view
            confirm = { [unowned self] in
                prompts.append($0)
                return confirms
            }
            report = { [unowned self] in
                notices.append($0)
                return choosesRedo
            }
            await rig.open()
        }

        var bar: LeoTurnBarView { host.turnBar }

        func showTurn(_ seq: Int) async {
            await rig.model.setScope(.turn(LeoTurnFixtures.range(seq)))
            await synced()
        }

        func synced() async {
            await rig.model.settle()
            await host.settle()
            await Task.yield()
            host.view.layoutSubtreeIfNeeded()
        }

        func close() async {
            await host.close()
            window.contentView = nil
            window.close()
        }
    }

    @Test func onlyATurnHasABarAndTheOtherScopesGiveItNoRoom() async {
        let shown = await Shown([LeoTurnFixtures.turn(1, preview: "fix it")])
        await shown.synced()
        #expect(shown.bar.isHidden)
        #expect(shown.host.diff.view.frame.maxY == shown.host.view.bounds.maxY)

        await shown.showTurn(1)
        #expect(!shown.bar.isHidden && shown.bar.titleLabel.stringValue == "fix it")
        #expect(shown.host.diff.view.frame.maxY == shown.bar.frame.minY && shown.bar.frame.height > 0)

        await shown.rig.model.setScope(.allChanges)
        await shown.synced()
        #expect(shown.bar.isHidden && shown.host.diff.view.frame.maxY == shown.host.view.bounds.maxY)
        await shown.close()
    }

    @Test func theButtonsFollowTheTurnsFlags() async {
        let shown = await Shown([
            LeoTurnFixtures.turn(3, undone: true, redoable: true), LeoTurnFixtures.turn(2, undoable: true),
            LeoTurnFixtures.turn(1, shared: true),
        ])

        await shown.showTurn(2)
        #expect(!shown.bar.undoButton.isHidden && shown.bar.undoButton.isEnabled)
        #expect(shown.bar.redoButton.isHidden && shown.bar.undoneLabel.isHidden && shown.bar.bannerLabel.isHiddenOrHasHiddenAncestor)

        await shown.showTurn(3)
        #expect(shown.bar.undoButton.isHidden && !shown.bar.undoneLabel.isHidden)
        #expect(!shown.bar.redoButton.isHidden && shown.bar.redoButton.isEnabled)

        await shown.showTurn(1)
        #expect(!shown.bar.undoButton.isHidden && !shown.bar.undoButton.isEnabled)
        #expect(!shown.bar.bannerLabel.isHiddenOrHasHiddenAncestor)
        #expect(shown.bar.bannerLabel.stringValue == "Shared workspace: other agents were active during this turn")

        shown.rig.base.working.send(true)
        await shown.showTurn(2)
        #expect(!shown.bar.undoButton.isEnabled)
        #expect(shown.bar.undoButton.accessibilityLabel() == "Undo Turn" && shown.bar.redoButton.accessibilityLabel() == "Redo Turn")
        await shown.close()
    }

    @Test func undoTurnAsksThenReportsDrift() async {
        let shown = await Shown([LeoTurnFixtures.turn(1, undoable: true)])
        await shown.showTurn(1)
        shown.rig.client.update { $0.changeFailure = LeoTurnError.drifted(paths: ["a.swift"]) }

        shown.bar.undoButton.performClick(nil)
        await leoWaitUntil { !shown.notices.isEmpty }

        #expect(shown.prompts.map(\.seq) == [1])
        #expect(shown.rig.client.changeCalls == [.undo(1)])
        #expect(shown.notices.map(\.paths) == [["a.swift"]])
        #expect(shown.notices.first?.offersRedo == false)
        await shown.close()
    }

    @Test func aPartialUndoOffersRedoAndChoosingItRedoes() async {
        let shown = await Shown([LeoTurnFixtures.turn(1, undoable: true)])
        await shown.showTurn(1)
        shown.choosesRedo = true
        shown.rig.client.update {
            $0.changeFailure = LeoTurnError.partial(paths: ["b.swift"])
            $0.listAfterChange = LeoTurnFixtures.list([LeoTurnFixtures.turn(1, undone: true, redoable: true)])
        }

        shown.bar.undoButton.performClick(nil)
        await leoWaitUntil { shown.rig.client.changeCalls.count == 2 }

        #expect(shown.rig.client.changeCalls == [.undo(1), .redo(1)])
        #expect(shown.notices.first?.offersRedo == true)
        await shown.close()
    }

    /// The daemon refuses some turns outright (a nested repository, a filter driver), finished or not.
    @Test func aCompletedTurnTheDaemonWontUndoKeepsUndoDisabled() async {
        let turn = LeoTurnSnapshot(seq: 1, outcome: .completed, undoable: false, baselineCommit: "base1", endCommit: "end1")
        let shown = await Shown([turn])
        await shown.showTurn(1)

        #expect(!shown.bar.undoButton.isHidden && !shown.bar.undoButton.isEnabled)
        #expect(!shown.rig.model.turnUndo.canUndo(1))
        shown.bar.undoButton.performClick(nil)
        await shown.synced()
        #expect(shown.prompts.isEmpty && shown.rig.client.changeCalls.isEmpty)
        await shown.close()
    }

    /// The list can still offer Redo while the daemon is finishing an interrupted restore.
    @Test func aRefusedRedoSaysWhy() async {
        let shown = await Shown([LeoTurnFixtures.turn(1, undone: true, redoable: true)])
        await shown.showTurn(1)
        shown.rig.client.update { $0.changeFailure = LeoTurnError.notRedoable() }

        shown.bar.redoButton.performClick(nil)
        await leoWaitUntil { !shown.notices.isEmpty }

        #expect(shown.rig.client.changeCalls == [.redo(1)])
        #expect(shown.notices == [LeoTurnChangeNotice(title: "Couldn\u{2019}t redo the turn", message: "This undo can't be redone.")])
        await shown.close()
    }

    @Test func theSheetsListEveryPathAndUndoIsNotTheDefault() {
        let paths = (0..<40).map { "folder/file\($0).swift" }
        let alert = LeoTurnUndoSheets.confirmation(LeoTurnUndoPrompt(seq: 1, fileCount: 40, paths: paths))

        let list = (alert.accessoryView as? NSScrollView)?.documentView as? NSTextView
        #expect(list?.string == paths.joined(separator: "\n"))
        #expect(alert.buttons.map(\.title) == ["Undo Turn", "Cancel"])
        #expect(alert.buttons[0].keyEquivalent.isEmpty && alert.buttons[0].hasDestructiveAction)

        let partial = LeoTurnUndoSheets.alert(LeoTurnChangeNotice(title: "t", message: "m", offersRedo: true))
        #expect(partial.buttons.map(\.title) == ["Redo", "OK"])
        #expect(partial.buttons.map(\.keyEquivalent) == ["", "\r"])
    }
}
