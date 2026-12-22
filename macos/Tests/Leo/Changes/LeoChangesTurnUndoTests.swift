import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Undo Turn and Redo: what lets them run, what they ask first, and what each answer comes to.
/// The daemon does the writing; these watch the requests it gets.
@MainActor
struct LeoChangesTurnUndoTests {
    private let undoable = [LeoTurnFixtures.turn(2, undoable: true), LeoTurnFixtures.turn(1)]
    private let redoable = [LeoTurnFixtures.turn(2, undone: true, redoable: true), LeoTurnFixtures.turn(1, undoable: true)]

    /// A rig showing turn `seq`, which changed `a.swift` and renamed `old.swift` to `new.swift`.
    private func shown(
        _ turns: [LeoTurnSnapshot], seq: Int = 2, configure: (inout LeoChangesDependencies) -> Void = { _ in }
    ) async -> LeoTurnRig {
        let rig = LeoTurnRig(turns: turns, configure: configure)
        let scope = LeoDiffScope.turn(LeoTurnFixtures.range(seq))
        let renamed = LeoChangedFile(
            diff: LeoFileDiff(
                path: "new.swift", oldPath: "old.swift", status: .renamed, similarity: 100, oldMode: nil, newMode: nil, isBinary: false,
                isSubmodule: false, hunks: [], isValidUTF8: true, oldBlob: nil, newBlob: nil),
            state: .loaded, additions: 0, deletions: 0)
        rig.turnSource.update {
            $0.lists[scope] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.swift"), renamed], scope: scope, base: nil)
        }
        await rig.open()
        await rig.model.setScope(scope)
        return rig
    }

    private func undo(_ rig: LeoTurnRig, _ seq: Int = 2, answer: Bool = true) async -> (LeoTurnChangeOutcome, [LeoTurnUndoPrompt]) {
        var prompts: [LeoTurnUndoPrompt] = []
        let outcome = await rig.model.turnUndo.undo(seq) { prompt in
            prompts.append(prompt)
            return answer
        }
        return (outcome, prompts)
    }

    @Test func undoAsksWithEveryPathThenUndoesAndRefreshes() async {
        let rig = await shown(undoable)
        rig.client.update { $0.listAfterChange = LeoTurnFixtures.list(self.redoable) }
        let lists = rig.client.listCalls
        rig.source.update { $0.probe = LeoChangesProbe(head: "h1", entries: [], badges: ["a.swift": .modified]) }

        let (outcome, prompts) = await undo(rig)

        #expect(outcome == .done)
        #expect(prompts == [LeoTurnUndoPrompt(seq: 2, fileCount: 2, paths: ["a.swift", "old.swift", "new.swift"])])
        #expect(rig.client.changeCalls == [.undo(2)])
        #expect(rig.client.listCalls > lists)
        #expect(rig.model.gitBadges == ["a.swift": .modified])
        // N-1 becomes undoable after N.
        #expect(rig.model.turnUndo.canUndo(1) == false, "its diff isn't the one shown")
        #expect(rig.model.turnList?.turn(seq: 1)?.undoable == true)
        #expect(!rig.model.turnUndo.canUndo(2) && rig.model.turnUndo.canRedo(2))
    }

    @Test func cancellingAsksNothingOfTheDaemon() async {
        let rig = await shown(undoable)

        let (outcome, prompts) = await undo(rig, answer: false)

        #expect(outcome == .cancelled && prompts.count == 1)
        #expect(rig.client.changeCalls.isEmpty)
        #expect(rig.model.turnUndo.canUndo(2), "nothing is left busy")
    }

    enum Gate: CaseIterable, Sendable {
        case notUndoable, offline, agentWorking, notTheShownTurn, noDiffLoaded
    }

    @Test(arguments: Gate.allCases)
    func aClosedGateMakesNoCallAndAsksNothing(gate: Gate) async {
        let rig = await shown(gate == .notUndoable ? [LeoTurnFixtures.turn(2)] : undoable)
        switch gate {
        case .notUndoable: break
        case .offline: rig.base.connection.send(false)
        case .agentWorking: rig.base.working.send(true)
        case .notTheShownTurn: await rig.model.setScope(.allChanges)
        case .noDiffLoaded:
            rig.turnSource.update { $0.failure = LeoGitError.failed(status: 128, stderr: "bad") }
            await rig.model.setScope(.allChanges)
            await rig.model.setScope(.turn(LeoTurnFixtures.range(2)))
        }
        await rig.model.settle()
        #expect(!rig.model.turnUndo.canUndo(2))

        let (outcome, prompts) = await undo(rig)

        #expect(outcome == .cancelled && prompts.isEmpty)
        #expect(rig.client.changeCalls.isEmpty)
    }

    /// The list still says undoable while the agent has started again.
    @Test func theAgentStartingToWorkWhileTheQuestionIsUpStopsTheUndo() async {
        let rig = await shown(undoable)

        let outcome = await rig.model.turnUndo.undo(2) { _ in
            rig.base.working.send(true)
            return true
        }

        #expect(outcome == .cancelled)
        #expect(rig.client.changeCalls.isEmpty)
    }

    @Test(arguments: [true, false])
    func anUnsavedTabOnAnyOfTheTurnsPathsRefusesBeforeAsking(isRedo: Bool) async {
        // The renamed file's old name, under the turn's root.
        let dirty = LeoEditorFileID(host: .local, path: "/turn-root/old.swift")
        let rig = await shown(isRedo ? redoable : undoable) { $0.isDirty = { $0 == dirty } }

        var prompts = 0
        let outcome = isRedo
            ? await rig.model.turnUndo.redo(2)
            : await rig.model.turnUndo.undo(2) { _ in
                prompts += 1
                return true
            }

        #expect(outcome == .refused("Save or undo your edits first"))
        #expect(prompts == 0 && rig.client.changeCalls.isEmpty)
    }

    @Test func driftShowsThePathsAndChangesNothing() async {
        let rig = await shown(undoable)
        rig.client.update { $0.changeFailure = LeoTurnError.drifted(paths: ["a.swift"]) }

        let (outcome, _) = await undo(rig)

        #expect(outcome == .drifted(["a.swift"]))
        #expect(rig.model.turnUndo.canUndo(2))
    }

    @Test func aPartialUndoNamesWhatWasNotRestoredAndCanBeRedone() async {
        let rig = await shown(undoable)
        rig.client.update {
            $0.changeFailure = LeoTurnError.partial(paths: ["new.swift"])
            $0.listAfterChange = LeoTurnFixtures.list(self.redoable)
        }

        let (outcome, _) = await undo(rig)
        #expect(outcome == .partial(paths: ["new.swift"], canRedo: true))

        rig.client.update {
            $0.changeFailure = nil
            $0.listAfterChange = LeoTurnFixtures.list(self.undoable)
        }
        #expect(await rig.model.turnUndo.redo(2) == .done)
        #expect(rig.client.changeCalls == [.undo(2), .redo(2)])
    }

    @Test func redoNeedsARedoableTurn() async {
        let rig = await shown(undoable)

        #expect(!rig.model.turnUndo.canRedo(2))
        #expect(await rig.model.turnUndo.redo(2) == .cancelled)
        #expect(rig.client.changeCalls.isEmpty)
    }

    @Test func aSecondClickWhileOneRunsSendsOneRequest() async {
        let gate = LeoDiffGate()
        let rig = await shown(undoable)
        rig.client.update { $0.changeGate = gate }

        let first = Task { await self.undo(rig) }
        await leoWaitUntil { !rig.client.changeCalls.isEmpty }
        #expect(rig.model.turnUndo.isBusy && !rig.model.turnUndo.canUndo(2))
        let (second, prompts) = await undo(rig)
        await gate.open()

        #expect(await first.value.0 == .done)
        #expect(second == .cancelled && prompts.isEmpty)
        #expect(rig.client.changeCalls == [.undo(2)])
        #expect(!rig.model.turnUndo.isBusy)
    }

    @Test func aTimeoutStillRefreshes() async {
        let rig = await shown(undoable)
        rig.client.update { $0.changeFailure = LeoDaemonError.transport("timed out") }
        let lists = rig.client.listCalls

        let (outcome, _) = await undo(rig)

        #expect(outcome == .refused(LeoDaemonError.transport("timed out").localizedDescription))
        #expect(rig.client.listCalls > lists)
    }

    @Test(arguments: [LeoTurnError.running, .notRedoable(), .notUndoable])
    func otherRefusalsSayWhy(error: LeoTurnError) async {
        let rig = await shown(undoable)
        rig.client.update { $0.changeFailure = error }

        let (outcome, _) = await undo(rig)

        #expect(outcome == .refused(error.localizedDescription))
    }
}
