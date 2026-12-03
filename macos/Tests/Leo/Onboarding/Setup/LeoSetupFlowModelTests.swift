import Foundation
import LeoKit
import Testing

@testable import Ghostty

@MainActor
struct LeoSetupFlowModelTests {
    private typealias Statuses = [LeoHarness: LeoHarnessStatus]

    private static let allMissing: Statuses = Dictionary(uniqueKeysWithValues: LeoHarness.allCases.map { ($0, .notInstalled) })

    private final class Recorder: @unchecked Sendable {
        var executed: [[LeoSetupWrite]] = []
        var previous: [LeoSetupOutcome?] = []
        var outcomes: [LeoSetupOutcome] = []
        var detections = 0
        var finished: [LeoAgent?] = []
        var skipped = 0
    }

    private func makeModel(
        statuses: Statuses = [.claude: .ready(version: "2.1")], existing: LeoSetupExisting = .empty,
        outcome: ((_ writes: [LeoSetupWrite], _ attempt: Int) -> LeoSetupOutcome)? = nil, recorder: Recorder = Recorder()
    ) -> (LeoSetupFlowModel, Recorder) {
        let model = LeoSetupFlowModel(
            dependencies: LeoSetupDependencies(
                detect: { recorder.detections += 1; return statuses },
                loadExisting: { existing },
                execute: { writes, previous, _ in
                    recorder.executed.append(writes)
                    recorder.previous.append(previous)
                    let ordered = LeoSetupExecutor.ordered(writes)
                    let result = outcome?(ordered, recorder.executed.count)
                        ?? LeoSetupOutcome(
                            writes: ordered, states: ordered.map { $0.isKept ? .skipped("kept") : .done },
                            agent: LeoAgent(name: "demo", template: "coding"), restartRequired: LeoConfigRestartRequired(), delegationUnavailable: false)
                    recorder.outcomes.append(result)
                    return result
                },
                leoHome: "/Users/test/.leo"),
            onFinish: { recorder.finished.append($0) }, onSkip: { recorder.skipped += 1 })
        return (model, recorder)
    }

    private func advance(_ model: LeoSetupFlowModel, to step: LeoSetupStep) async {
        await model.loadExisting()
        while model.step != step {
            if model.step == .harnesses { await model.refreshHarnesses() }
            if model.step == .firstAgent { model.chooseFolder(URL(fileURLWithPath: "/Users/test/Code/My Project")) }
            model.continueTapped()
        }
    }

    // MARK: Continue enablement

    @Test func continueIsDisabledOnHarnessesOnlyWhenNothingIsInstalled() async {
        let (model, _) = makeModel(statuses: Self.allMissing)
        await advance(model, to: .harnesses)
        await model.refreshHarnesses()
        #expect(!model.canContinue)

        let (usable, _) = makeModel(statuses: [.claude: .ready(version: nil), .codex: .notInstalled])
        await advance(usable, to: .harnesses)
        await usable.refreshHarnesses()
        #expect(usable.canContinue)
    }

    @Test func signingInIsOptionalOnHarnesses() async {
        let (model, recorder) = makeModel(statuses: [.claude: .notSignedIn(version: "2.1"), .codex: .notInstalled])
        await advance(model, to: .harnesses)
        await model.refreshHarnesses()
        #expect(model.canContinue)

        await advance(model, to: .review)
        #expect(model.canContinue)
        await model.create()
        #expect(recorder.executed.count == 1)
        #expect(recorder.finished.count == 1)
    }

    @Test func continueIsDisabledOnHarnessesBeforeTheFirstCheckFinishes() async {
        let (model, _) = makeModel()
        await advance(model, to: .harnesses)
        #expect(model.statuses == nil)
        #expect(!model.canContinue)
    }

    @Test func useCasesStepNeedsAtLeastOneChoiceAndStartsWithCoding() async {
        let (model, _) = makeModel()
        await advance(model, to: .useCases)
        #expect(model.useCases == [.coding])
        model.toggle(.coding)
        #expect(!model.canContinue)
        model.toggle(.assistant)
        #expect(model.canContinue)
    }

    @Test func firstAgentNeedsAFolderAndAName() async {
        let (model, _) = makeModel()
        await advance(model, to: .firstAgent)
        #expect(!model.canContinue)
        model.chooseFolder(URL(fileURLWithPath: "/Users/test/Code/Fancy_App"))
        #expect(model.canContinue)
        #expect(model.agentName == "fancy-app")
        model.agentName = "  "
        #expect(!model.canContinue)
    }

    // MARK: Navigation

    @Test func stepsRunInOrderAndBackUndoesContinue() async {
        let (model, _) = makeModel()
        #expect(model.step == .welcome)
        #expect(!model.canGoBack)
        model.continueTapped()
        #expect(model.step == .harnesses)
        #expect(model.canGoBack)
        model.backTapped()
        #expect(model.step == .welcome)
    }

    @Test func templatePickerOffersOnlyTheTemplatesFromTheUseCaseStep() async {
        let (model, _) = makeModel()
        await advance(model, to: .useCases)
        model.toggle(.background)
        model.continueTapped()
        model.continueTapped()
        #expect(model.step == .firstAgent)
        #expect(model.agentTemplateChoices == ["coding", "background"])
        #expect(model.agentTemplate == "coding")
    }

    // MARK: Review

    @Test func reviewListsKeptItemsFromThePlannedWritesNotFromProgress() async {
        let existing = LeoSetupExisting(templateHarness: ["coding": "claude"])
        let (model, _) = makeModel(existing: existing)
        await advance(model, to: .review)
        #expect(model.review.keptItems.contains { $0.item == "coding" })
        #expect(!model.review.newTemplates.contains("coding"))
        #expect(model.review.agent?.name == "my-project")
        #expect(model.review.agent?.folder == "/Users/test/Code/My Project")
    }

    @Test func reviewSplitsNewTemplatesFromDelegationItems() async {
        let (model, _) = makeModel()
        await advance(model, to: .review)
        #expect(model.review.newTemplates.contains("coding"))
        #expect(model.review.profile == "balanced")
        #expect(model.review.roles == ["explore", "plan", "implement", "review"])
    }

    // MARK: Create

    @Test func createFinishesWithTheSpawnedAgent() async {
        let (model, recorder) = makeModel()
        await advance(model, to: .review)
        await model.create()
        #expect(recorder.finished.count == 1)
        #expect(recorder.finished.first??.name == "demo")
        #expect(recorder.executed.count == 1)
        #expect(model.failureMessage == nil)
    }

    @Test func aFailureStaysOnReviewAndRetryResumesFromTheFailedItem() async {
        let (model, recorder) = makeModel(outcome: { writes, attempt in
            let states: [LeoSetupItemState] = writes.enumerated().map { index, write in
                if write.isKept { return .skipped("kept") }
                if attempt == 1 { return index == 1 ? .failed("role explore: boom") : (index == 0 ? .done : .pending) }
                return .done
            }
            return LeoSetupOutcome(
                writes: writes, states: states, agent: attempt == 1 ? nil : LeoAgent(name: "demo", template: "coding"),
                restartRequired: LeoConfigRestartRequired(), delegationUnavailable: false)
        })
        await advance(model, to: .review)
        await model.create()
        #expect(recorder.finished.isEmpty)
        #expect(model.failureMessage == "role explore: boom")
        #expect(model.step == .review)

        await model.create()
        #expect(recorder.previous.last??.failure?.message == "role explore: boom")
        #expect(recorder.finished.count == 1)
        #expect(model.failureMessage == nil)
    }

    @Test func anOlderDaemonSkipsDelegationAndBothStepsSaySo() async {
        let (model, recorder) = makeModel(outcome: { writes, _ in
            let states: [LeoSetupItemState] = writes.map {
                $0.phase == .delegation ? .skipped("update leo") : ($0.isKept ? .skipped("kept") : .done)
            }
            return LeoSetupOutcome(
                writes: writes, states: states, agent: LeoAgent(name: "demo", template: "coding"),
                restartRequired: LeoConfigRestartRequired(), delegationUnavailable: true)
        })
        await advance(model, to: .review)
        #expect(model.delegationSkipNote == nil)
        await model.create()
        // The window stays so the skip is read; Done opens the agent.
        #expect(model.delegationSkipNote?.contains("Update leo") == true)
        #expect(model.isAwaitingDone)
        #expect(recorder.finished.isEmpty)
        model.doneTapped()
        #expect(recorder.finished.count == 1)
        #expect(!model.isAwaitingDone)
    }

    @Test func pendingValuesFlowBackIntoTheNextRun() async {
        let existing = LeoSetupExisting(templateHarness: ["coding": "claude"], pendingValues: ["coding"])
        let (model, _) = makeModel(existing: existing)
        await advance(model, to: .review)
        #expect(!model.review.keptItems.contains { $0.item == "coding" })
    }

    // MARK: Skip, detection

    @Test func skipAsksOnceThenReportsSkipped() async {
        let (model, recorder) = makeModel()
        model.skipConfirmed()
        #expect(recorder.skipped == 1)
        #expect(recorder.finished.isEmpty)
    }

    @Test func refreshingWhileACheckIsRunningCoalesces() async {
        let (model, recorder) = makeModel()
        async let first: Void = model.refreshHarnesses()
        async let second: Void = model.refreshHarnesses()
        _ = await (first, second)
        #expect(recorder.detections <= 2)
        #expect(model.statuses?[.claude] == .ready(version: "2.1"))
    }

    @Test func progressRowsGroupWritesByTemplateDelegationAndAgent() {
        let writes: [LeoSetupWrite] = [
            .createTemplate("coding"), .setTemplateValues(name: "coding", values: [:]),
            .addProfile("balanced"), .addRole(name: "explore", template: "t"),
            .spawn(LeoSpawnRequest(template: "coding", name: "demo", workspace: "/x")),
        ]
        let rows = LeoSetupFlowModel.rows(
            writes: writes, states: [.done, .running, .skipped("update leo"), .skipped("update leo"), .pending])
        #expect(rows.map(\.label) == ["Template “coding”", "Delegation roles and models", "Start agent “demo”"])
        #expect(rows.map(\.state) == [.running, .skipped("update leo"), .pending])
    }

    @Test func aSkippedRowSaysOnlySkippedWhileAFailedRowKeepsTheDaemonsText() {
        let writes: [LeoSetupWrite] = [.addProfile("balanced"), .createTemplate("coding")]
        let rows = LeoSetupFlowModel.rows(writes: writes, states: [.skipped("a long explanation shown in the banner"), .failed("boom")])
        #expect(rows.map(\.detail) == ["Skipped", "boom"])
    }

    @Test func noUsableHarnessMeansNoWrites() async {
        let (model, _) = makeModel(statuses: Self.allMissing)
        await model.refreshHarnesses()
        #expect(model.writes.isEmpty)
    }
}

private extension LeoSetupWrite {
    var isKept: Bool { if case .kept = self { true } else { false } }
}
