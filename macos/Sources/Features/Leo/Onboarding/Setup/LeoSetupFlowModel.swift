import Combine
import Foundation
import LeoKit

enum LeoSetupStep: Int, CaseIterable, Sendable {
    case welcome, harnesses, useCases, delegation, firstAgent, review

    var title: String {
        switch self {
        case .welcome: "Welcome to Leo"
        case .harnesses: "Your coding agents"
        case .useCases: "What will you use agents for?"
        case .delegation: "Delegation"
        case .firstAgent: "Your first agent"
        case .review: "Review and create"
        }
    }
}

/// Everything the flow needs from outside, so the model runs against fakes.
struct LeoSetupDependencies: Sendable {
    /// Probes every harness. Runs off the main thread.
    var detect: @Sendable () async -> [LeoHarness: LeoHarnessStatus]
    /// What the daemon holds now (templates, agents, delegation, pending values).
    var loadExisting: @Sendable () async throws -> LeoSetupExisting
    /// Runs the writes, resuming `previous`, and persists whatever must outlive the window.
    var execute: @Sendable ([LeoSetupWrite], LeoSetupOutcome?, @escaping @Sendable (Int, LeoSetupItemState) -> Void) async -> LeoSetupOutcome
    var leoHome: String
}

/// The review step's summary, taken from the planned writes (never from progress).
struct LeoSetupReview: Equatable {
    struct Agent: Equatable {
        let name: String
        let template: String
        let folder: String
    }

    var newTemplates: [String] = []
    var profile: String?
    var roles: [String] = []
    var keptItems: [LeoSetupKept] = []
    var agent: Agent?
}

/// One line of the review's progress list: a template, the delegation block or the agent.
struct LeoSetupProgressRow: Equatable, Identifiable {
    let id: String
    let label: String
    let state: LeoSetupItemState

    /// Short text beside the row. A skip's explanation lives in the banner, not here.
    var detail: String? {
        switch state {
        case .skipped: "Skipped"
        case .failed(let message): message
        default: nil
        }
    }
}

struct LeoSetupDelegationRow: Equatable, Identifiable {
    let role: String
    let harness: String
    let model: String
    let effort: String
    var id: String { role }
}

/// The setup window's state: step navigation, what each step has chosen, and
/// the create run. No views, no daemon: everything outside is injected.
@MainActor final class LeoSetupFlowModel: ObservableObject {
    static let delegationSkipNote =
        "Delegation was skipped: this Mac's leo is too old to set it up from the app. Update leo, then run Help › Set Up Leo… again."

    @Published private(set) var step: LeoSetupStep = .welcome
    /// nil until the first check finishes.
    @Published private(set) var statuses: [LeoHarness: LeoHarnessStatus]?
    @Published private(set) var isChecking = false
    @Published private(set) var existing: LeoSetupExisting = .empty
    @Published private(set) var useCases: Set<LeoUseCase> = [.coding]
    @Published var tier: LeoSetupTier = .balanced
    @Published private(set) var folder: URL?
    @Published var agentName = ""
    @Published var chosenTemplate: String?
    @Published private(set) var outcome: LeoSetupOutcome?
    @Published private(set) var isRunning = false
    @Published private(set) var liveStates: [LeoSetupItemState] = []
    @Published private(set) var failureMessage: String?
    /// A run finished but left something the person should read (an older daemon
    /// skipped delegation), so the window waits for Done.
    @Published private(set) var isAwaitingDone = false
    /// The harness whose Sign in sheet is open.
    @Published var signIn: LeoHarness?
    /// Set once the window is done with (created, skipped), so closing it doesn't ask again.
    private(set) var isFinished = false

    private let dependencies: LeoSetupDependencies
    private let onFinish: (LeoAgent?) -> Void
    private let onSkip: () -> Void
    private var recheckRequested = false

    init(dependencies: LeoSetupDependencies, onFinish: @escaping (LeoAgent?) -> Void, onSkip: @escaping () -> Void) {
        self.dependencies = dependencies
        self.onFinish = onFinish
        self.onSkip = onSkip
    }

    // MARK: derived

    var plan: LeoSetupPlan {
        leoSetupPlan(statuses: statuses ?? [:], tier: tier, useCases: useCases, leoHome: dependencies.leoHome)
    }

    var agentTemplateChoices: [String] { plan.useCaseTemplates.map(\.name) }

    var agentTemplate: String? {
        let choices = agentTemplateChoices
        if let chosenTemplate, choices.contains(chosenTemplate) { return chosenTemplate }
        return choices.contains("coding") ? "coding" : choices.first
    }

    /// The name the daemon will get: sanitised, and made unique against existing agents.
    var effectiveAgentName: String { LeoAgentName.sanitize(agentName, taken: existing.agentNames) }

    private var agentSpec: LeoSetupAgentSpec? {
        guard let folder, let template = agentTemplate, !agentName.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return LeoSetupAgentSpec(name: agentName, folder: folder.path, template: template)
    }

    var writes: [LeoSetupWrite] { leoSetupWrites(plan: plan, existing: existing, agent: agentSpec) }

    var review: LeoSetupReview {
        var review = LeoSetupReview()
        for write in writes {
            switch write {
            case .createTemplate(let name): review.newTemplates.append(name)
            case .setTemplateValues(let name, _) where !review.newTemplates.contains(name): review.newTemplates.append(name)
            case .addProfile(let name): review.profile = name
            case .addRole(let name, _): review.roles.append(name)
            case .kept(let kept): review.keptItems.append(kept)
            case .spawn(let request):
                review.agent = .init(name: request.name ?? "", template: request.template ?? "", folder: request.workspace ?? "")
            case .setTemplateValues, .setCell, .setRoleUseFor: break
            }
        }
        return review
    }

    var delegationRows: [LeoSetupDelegationRow] {
        let plan = plan
        return plan.cells.map { cell in
            let harness = plan.delegationTemplates.first { $0.name == cell.template }?.values["harness"]?.stringValue ?? ""
            return LeoSetupDelegationRow(
                role: cell.role, harness: harness, model: cell.model.isEmpty ? "default" : cell.model, effort: cell.effort)
        }
    }

    /// Shown on the Delegation and Review steps once a run found the daemon too old.
    var delegationSkipNote: String? { outcome?.delegationUnavailable == true ? Self.delegationSkipNote : nil }

    var progressRows: [LeoSetupProgressRow] {
        let ordered = outcome?.writes ?? LeoSetupExecutor.ordered(writes)
        let states = isRunning || outcome == nil ? liveStates : (outcome?.states ?? [])
        return Self.rows(writes: ordered, states: states)
    }

    // MARK: navigation

    var canGoBack: Bool { step != .welcome && !isRunning && !isAwaitingDone }

    var canContinue: Bool {
        switch step {
        case .welcome, .delegation: true
        case .harnesses: statuses?.values.contains { $0.isInstalled } == true
        case .useCases: !useCases.isEmpty
        case .firstAgent: agentSpec != nil
        case .review: isAwaitingDone || (!isRunning && agentSpec != nil && !writes.isEmpty)
        }
    }

    func continueTapped() {
        guard canContinue, let next = LeoSetupStep(rawValue: step.rawValue + 1) else { return }
        step = next
        if next == .review { Task { await loadExisting() } }
    }

    func backTapped() {
        guard canGoBack, let previous = LeoSetupStep(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    func toggle(_ useCase: LeoUseCase) {
        if useCases.contains(useCase) { useCases.remove(useCase) } else { useCases.insert(useCase) }
    }

    func chooseFolder(_ url: URL) {
        folder = url
        agentName = LeoAgentName.sanitize(url.lastPathComponent)
    }

    func skipConfirmed() {
        guard !isFinished else { return }
        isFinished = true
        onSkip()
    }

    // MARK: async work

    func loadExisting() async {
        if let loaded = try? await dependencies.loadExisting() { existing = loaded }
    }

    /// Probes every harness. A call during a check queues one more check, so the
    /// answer is never older than the last request.
    func refreshHarnesses() async {
        guard !isChecking else { recheckRequested = true; return }
        isChecking = true
        repeat {
            recheckRequested = false
            statuses = await dependencies.detect()
        } while recheckRequested
        isChecking = false
    }

    func create() async {
        guard step == .review, canContinue, !isAwaitingDone else { return }
        isRunning = true
        failureMessage = nil
        let planned = writes
        liveStates = Array(repeating: .pending, count: planned.count)
        let result = await dependencies.execute(planned, outcome) { [weak self] index, state in
            Task { @MainActor in self?.progressed(index, state) }
        }
        isRunning = false
        outcome = result
        liveStates = result.states
        if let failure = result.failure {
            failureMessage = failure.message
            return
        }
        guard result.isComplete else { return }
        if result.delegationUnavailable {
            isAwaitingDone = true
            return
        }
        finish(result.agent)
    }

    /// Done, after a run that left a note to read.
    func doneTapped() {
        guard isAwaitingDone else { return }
        isAwaitingDone = false
        finish(outcome?.agent)
    }

    private func finish(_ agent: LeoAgent?) {
        isFinished = true
        onFinish(agent)
    }

    private func progressed(_ index: Int, _ state: LeoSetupItemState) {
        guard isRunning, liveStates.indices.contains(index) else { return }
        liveStates[index] = state
    }

    // MARK: progress rows

    /// One row per template, one for the delegation block and one for the agent;
    /// a row's state is the worst or least-finished of its writes.
    static func rows(writes: [LeoSetupWrite], states: [LeoSetupItemState]) -> [LeoSetupProgressRow] {
        var order: [String] = []
        var labels: [String: String] = [:]
        var grouped: [String: [LeoSetupItemState]] = [:]
        for (index, write) in writes.enumerated() {
            let state = states.indices.contains(index) ? states[index] : .pending
            let key: String, label: String
            switch write {
            case .kept: continue
            case .createTemplate(let name), .setTemplateValues(let name, _): (key, label) = ("template:\(name)", "Template “\(name)”")
            case .addProfile, .addRole, .setCell, .setRoleUseFor: (key, label) = ("delegation", "Delegation roles and models")
            case .spawn(let request): (key, label) = ("spawn", "Start agent “\(request.name ?? "")”")
            }
            if grouped[key] == nil { order.append(key) }
            labels[key] = label
            grouped[key, default: []].append(state)
        }
        return order.map { LeoSetupProgressRow(id: $0, label: labels[$0] ?? $0, state: aggregate(grouped[$0] ?? [])) }
    }

    private static func aggregate(_ states: [LeoSetupItemState]) -> LeoSetupItemState {
        if let failed = states.first(where: { if case .failed = $0 { true } else { false } }) { return failed }
        if states.contains(.running) { return .running }
        let isFinished: (LeoSetupItemState) -> Bool = {
            switch $0 {
            case .done, .skipped: true
            default: false
            }
        }
        if states.allSatisfy(isFinished) {
            let skipped = states.compactMap { state -> String? in if case .skipped(let reason) = state { reason } else { nil } }
            return skipped.count == states.count ? .skipped(skipped.first ?? "") : .done
        }
        return states.contains(where: isFinished) ? .running : .pending
    }
}
