import Foundation
import Testing

@testable import LeoKit

struct LeoSetupPresetsTests {
    private static let ready = LeoHarnessStatus.ready(version: "1.0")

    private func plan(
        _ statuses: [LeoHarness: LeoHarnessStatus], tier: LeoSetupTier = .balanced, useCases: Set<LeoUseCase> = [.coding]
    ) -> LeoSetupPlan {
        leoSetupPlan(statuses: statuses, tier: tier, useCases: useCases)
    }

    private func cell(_ plan: LeoSetupPlan, _ role: String) -> LeoRoleCellSpec? {
        plan.cells.first { $0.role == role }
    }

    @Test("claude+codex Balanced routes review to codex reader at high")
    func claudeCodexBalancedRoutesReviewToCodexReader() {
        let plan = plan([.claude: Self.ready, .codex: Self.ready])
        #expect(cell(plan, "review") == LeoRoleCellSpec(role: "review", template: "leo-codex-reader", model: "", effort: "high"))
        #expect(cell(plan, "explore") == LeoRoleCellSpec(role: "explore", template: "leo-claude-reader", model: "haiku", effort: "medium"))
        #expect(cell(plan, "plan") == LeoRoleCellSpec(role: "plan", template: "leo-claude-reader", model: "opus", effort: "high"))
        #expect(cell(plan, "implement") == LeoRoleCellSpec(role: "implement", template: "leo-claude-worker", model: "sonnet", effort: "high"))
    }

    @Test("a lone harness serves every role, reviewing through its own reader")
    func singleHarnessCollapses() {
        let plan = plan([.codex: Self.ready])
        #expect(plan.cells.map(\.template).allSatisfy { $0.hasPrefix("leo-codex-") })
        #expect(cell(plan, "review")?.template == "leo-codex-reader")
        #expect(Set(plan.delegationTemplates.map(\.name)) == ["leo-codex-reader", "leo-codex-worker"])
    }

    @Test("review never routes to an Unknown harness while a Ready one can take it")
    func reviewSkipsUnknownSecondary() {
        let plan = plan([.claude: Self.ready, .antigravity: .unknown(version: "1.5")])
        #expect(plan.primary == .claude)
        #expect(plan.secondary == nil)
        #expect(cell(plan, "review")?.template == "leo-claude-reader")
        #expect(Set(plan.delegationTemplates.map(\.name)) == ["leo-claude-reader", "leo-claude-worker"])
    }

    @Test("an Unknown harness is a primary only when nothing is Ready, and then serves review too")
    func unknownPrimaryWhenNothingIsReady() {
        let plan = plan([.claude: .unknown(version: nil), .antigravity: .unknown(version: nil)])
        #expect(plan.primary == .claude)
        #expect(plan.secondary == nil)
        #expect(cell(plan, "review")?.template == "leo-claude-reader")
    }

    @Test("Ready outranks Unknown, and rank orders within a status")
    func readyOutranksUnknown() {
        let unknownClaude = plan([.claude: .unknown(version: nil), .codex: Self.ready])
        #expect(unknownClaude.primary == .codex)
        #expect(unknownClaude.secondary == nil)
        let rank = plan([.pi: Self.ready, .opencode: Self.ready, .antigravity: Self.ready])
        #expect(rank.primary == .opencode)
        #expect(rank.secondary == .pi)
    }

    @Test("not installed harnesses are never used; signed-out ones only when nothing is signed in")
    func unusableHarnessesAreSkipped() {
        let plan = plan([.claude: .notSignedIn(version: "1"), .codex: .notInstalled, .pi: Self.ready])
        #expect(plan.primary == .pi)
        #expect(plan.secondary == nil)
    }

    @Test("a signed-out harness still gets a plan, so onboarding never waits on sign-in")
    func signedOutHarnessStillPlans() {
        let plan = plan([.claude: .notSignedIn(version: "1"), .codex: .notInstalled], useCases: [.coding])
        #expect(plan.primary == .claude)
        #expect(plan.secondary == nil)
        #expect(plan.useCaseTemplates.map(\.name) == ["coding"])
        #expect(!plan.delegationTemplates.isEmpty && !plan.cells.isEmpty)
    }

    @Test("a signed-in harness outranks a signed-out one; review's second opinion needs a signed-in harness")
    func signedOutNeverOutranksSignedIn() {
        let plan = plan([.claude: .notSignedIn(version: nil), .pi: .unknown(version: nil), .codex: Self.ready])
        #expect(plan.primary == .codex)
        #expect(plan.secondary == nil)
    }

    @Test("no installed harness yields an empty plan")
    func noUsableHarness() {
        let plan = plan([.claude: .notInstalled, .codex: .notInstalled])
        #expect(plan.primary == nil)
        #expect(plan.useCaseTemplates.isEmpty && plan.delegationTemplates.isEmpty && plan.cells.isEmpty)
    }

    @Test("non-claude harnesses never pin a model", arguments: LeoSetupTier.allCases)
    func nonClaudeModelsStayUnset(tier: LeoSetupTier) {
        let plan = plan([.codex: Self.ready, .opencode: Self.ready], tier: tier, useCases: Set(LeoUseCase.allCases))
        #expect(plan.cells.allSatisfy { $0.model.isEmpty })
        #expect(plan.useCaseTemplates.allSatisfy { $0.values["model"] == nil })
    }

    @Test("every harness set × tier is complete, consistent and inside the common effort allowlist")
    func everyCombinationIsWellFormed() {
        let common: Set<String> = ["low", "medium", "high", "xhigh"]
        let harnesses = LeoHarness.allCases
        for mask in 1..<(1 << harnesses.count) {
            let statuses = Dictionary(uniqueKeysWithValues: harnesses.enumerated().map { index, harness in
                (harness, mask & (1 << index) != 0 ? Self.ready : LeoHarnessStatus.notInstalled)
            })
            for tier in LeoSetupTier.allCases {
                let plan = plan(statuses, tier: tier)
                #expect(plan.cells.map(\.role) == LeoSetupPresets.roles.map(\.name))
                #expect(plan.cells.allSatisfy { common.contains($0.effort) })
                let templateNames = Set(plan.delegationTemplates.map(\.name))
                #expect(plan.cells.allSatisfy { templateNames.contains($0.template) })
                #expect(plan.profileName == tier.profileName)
            }
        }
    }

    @Test("tiers vary effort, not routing, on a lone non-claude harness")
    func tiersVaryEffort() {
        let efforts = LeoSetupTier.allCases.map { tier in
            plan([.codex: Self.ready], tier: tier).cells.map(\.effort)
        }
        #expect(efforts[0] == ["low", "medium", "medium", "low"])
        #expect(efforts[1] == ["low", "high", "medium", "high"])
        #expect(efforts[2] == ["medium", "xhigh", "high", "xhigh"])
    }

    @Test("use cases map to their fixed templates on the best harness")
    func useCaseTemplates() {
        let plan = plan([.claude: Self.ready], useCases: Set(LeoUseCase.allCases))
        #expect(plan.useCaseTemplates.map(\.name) == ["coding", "assistant", "background"])
        let coding = plan.useCaseTemplates[0].values
        #expect(coding["harness"] == .string("claude"))
        #expect(coding["model"] == .string("sonnet"))
        #expect(coding["harness_options"] == .object(["permission_mode": .string("acceptEdits")]))
        #expect(coding["workspace"] == nil)
        #expect(plan.useCaseTemplates[1].values["workspace"] == .string("~/.leo/workspace"))
        #expect(plan.useCaseTemplates[1].values["harness_options"] == .object(["remote_control": .bool(true)]))
        #expect(plan.useCaseTemplates[2].values["idle_suspend_after"] == .string("1h"))
    }

    @Test("codex coding template uses approve-for-me; background leaves it unset")
    func codexPermissions() {
        let plan = plan([.codex: Self.ready], useCases: [.coding, .background])
        #expect(plan.useCaseTemplates[0].values["harness_options"] == .object(["permission_mode": .string("approve-for-me")]))
        #expect(plan.useCaseTemplates[1].values["harness_options"] == nil)
    }

    @Test("reader templates cannot write; worker mirrors coding")
    func readerAndWorkerOptions() {
        let plan = plan([.claude: Self.ready, .codex: Self.ready])
        let codexOnly = self.plan([.codex: Self.ready])
        func options(_ name: String) -> LeoConfigValue? {
            (plan.delegationTemplates + codexOnly.delegationTemplates).first { $0.name == name }?.values["harness_options"]
        }
        #expect(options("leo-claude-reader") == .object([
            "permission_mode": .string("dontAsk"),
            "disallowed_tools": .list([.string("Edit"), .string("Write"), .string("NotebookEdit")]),
        ]))
        #expect(options("leo-codex-reader") == .object(["permission_mode": .string("read-only")]))
        #expect(options("leo-claude-worker") == .object(["permission_mode": .string("acceptEdits")]))
        #expect(options("leo-codex-worker") == .object(["permission_mode": .string("approve-for-me")]))
    }

    @Test("roles carry a description and templates only exist for harnesses a cell uses")
    func rolesAndTemplateScope() {
        let plan = plan([.claude: Self.ready, .codex: Self.ready, .pi: Self.ready], tier: .economy)
        #expect(plan.roles.map(\.name) == ["explore", "plan", "implement", "review"])
        #expect(plan.roles.allSatisfy { !$0.useFor.isEmpty })
        let used = Set(plan.cells.map(\.template))
        #expect(Set(plan.delegationTemplates.map(\.name)) == used)
    }
}
