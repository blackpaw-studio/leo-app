import Foundation
import Testing

@testable import LeoKit

struct LeoSetupMergeTests {
    private static let ready = LeoHarnessStatus.ready(version: nil)

    private func plan(
        _ statuses: [LeoHarness: LeoHarnessStatus] = [.claude: ready, .codex: ready], tier: LeoSetupTier = .balanced,
        useCases: Set<LeoUseCase> = [.coding]
    ) -> LeoSetupPlan {
        leoSetupPlan(statuses: statuses, tier: tier, useCases: useCases)
    }

    private func writes(_ plan: LeoSetupPlan, _ existing: LeoSetupExisting = .empty, agent: LeoSetupAgentSpec? = nil) -> [LeoSetupWrite] {
        leoSetupWrites(plan: plan, existing: existing, agent: agent)
    }

    private func kept(_ writes: [LeoSetupWrite]) -> [LeoSetupKept] {
        writes.compactMap { if case .kept(let kept) = $0 { kept } else { nil } }
    }

    private func created(_ writes: [LeoSetupWrite]) -> [String] {
        writes.compactMap { if case .createTemplate(let name) = $0 { name } else { nil } }
    }

    @Test("existing coding template is kept and summarised, not written")
    func existingTemplateIsKept() {
        let existing = LeoSetupExisting(templateHarness: ["coding": "claude"])
        let result = writes(plan(), existing)
        #expect(!created(result).contains("coding"))
        #expect(kept(result).contains { $0.item == "coding" && $0.reason.contains("already exists") })
    }

    @Test("a template this setup created whose values never landed gets a values write on re-merge, no create")
    func pendingTemplateGetsItsValues() {
        let built = plan()
        let existing = LeoSetupExisting(templateHarness: ["coding": ""], pendingValues: ["coding"])
        let result = writes(built, existing)
        #expect(result.contains(.setTemplateValues(name: "coding", values: built.useCaseTemplates[0].values)))
        #expect(!created(result).contains("coding"))
        #expect(!kept(result).contains { $0.item == "coding" })
    }

    @Test("a template that isn't pending stays kept even with no harness set")
    func nonPendingEmptyTemplateStaysKept() {
        let existing = LeoSetupExisting(templateHarness: ["coding": "", "assistant": ""])
        let result = writes(plan(useCases: [.coding, .assistant]), existing)
        #expect(kept(result).contains { $0.item == "coding" } && kept(result).contains { $0.item == "assistant" })
        #expect(!result.contains { if case .setTemplateValues(let name, _) = $0 { name == "coding" || name == "assistant" } else { false } })
    }

    @Test("a pending name that is no longer on the machine is created afresh")
    func pendingButGoneIsRecreated() {
        let result = writes(plan(), LeoSetupExisting(pendingValues: ["coding"]))
        #expect(created(result).contains("coding"))
    }

    @Test("a fresh config creates templates, then the profile (which creates and activates the block), then roles and cells")
    func freshConfigWritesEverythingInOrder() throws {
        let built = plan()
        let result = writes(built)
        #expect(created(result) == ["coding", "leo-claude-reader", "leo-claude-worker", "leo-codex-reader"])
        let delegation = result.filter { !$0.isTemplateWrite }
        #expect(delegation.first == .addProfile("balanced"))
        let templateWrites = result.filter(\.isTemplateWrite)
        #expect(templateWrites.contains(.setTemplateValues(name: "coding", values: built.useCaseTemplates[0].values)))
        let create = templateWrites.firstIndex(of: .createTemplate("coding"))
        let values = templateWrites.firstIndex(of: .setTemplateValues(name: "coding", values: built.useCaseTemplates[0].values))
        #expect(try #require(create) < #require(values))
        #expect(delegation.contains(.addRole(name: "review", template: "leo-codex-reader")))
        #expect(delegation.contains(.setCell(profile: "balanced", role: "review", target: LeoDelegationTarget(template: "leo-codex-reader", model: "", effort: "high"))))
        #expect(delegation.contains(.setRoleUseFor(role: "plan", text: LeoSetupPresets.roles[1].useFor)))
        let firstRole = delegation.firstIndex { if case .addRole = $0 { true } else { false } }
        let firstCell = delegation.firstIndex { if case .setCell = $0 { true } else { false } }
        #expect(try #require(firstRole) < #require(firstCell))
    }

    @Test("with a delegation block the profile is added but not activated, and only missing roles are added")
    func existingDelegationOnlyAdds() {
        let existing = LeoSetupExisting(
            templateHarness: ["leo-claude-reader": "claude", "leo-claude-worker": "claude", "leo-codex-reader": "codex"],
            delegationConfigured: true, roles: ["explore", "plan", "implement"], profiles: ["default"]
        )
        let result = writes(plan(), existing)
        #expect(result.contains(.addProfile("balanced")))
        #expect(result.contains(.addRole(name: "review", template: "leo-codex-reader")))
        #expect(!result.contains(.addRole(name: "plan", template: "leo-claude-reader")))
        #expect(!result.contains(.setRoleUseFor(role: "plan", text: LeoSetupPresets.roles[1].useFor)))
        #expect(kept(result).contains { $0.item == "plan" })
        #expect(result.contains(.setCell(profile: "balanced", role: "plan", target: LeoDelegationTarget(template: "leo-claude-reader", model: "opus", effort: "high"))))
    }

    @Test("an existing profile of the same name is kept with all its cells")
    func existingProfileIsKept() {
        let existing = LeoSetupExisting(delegationConfigured: true, roles: ["explore", "plan", "implement", "review"], profiles: ["balanced"])
        let result = writes(plan(), existing)
        #expect(!result.contains(.addProfile("balanced")))
        #expect(!result.contains { if case .setCell = $0 { true } else { false } })
        #expect(kept(result).contains { $0.item == "balanced" })
    }

    @Test("a kept template on another harness drops that cell's model and effort and says so")
    func keptTemplateWithOtherHarnessDropsOverrides() {
        let existing = LeoSetupExisting(
            templateHarness: ["leo-codex-reader": "claude"], delegationConfigured: true,
            roles: ["explore", "plan", "implement", "review"], profiles: []
        )
        let result = writes(plan(), existing)
        #expect(result.contains(.setCell(profile: "balanced", role: "review", target: LeoDelegationTarget(template: "leo-codex-reader"))))
        #expect(kept(result).contains { $0.item == "review" && $0.reason.contains("claude") })
    }

    @Test("the agent spawns from the chosen template with the folder as its workspace, and no repo")
    func agentWrites() {
        let agent = LeoSetupAgentSpec(name: "My Project!", folder: "/Users/me/code/my-project", template: "coding")
        let result = writes(plan(), agent: agent)
        #expect(result.last == .spawn(LeoSpawnRequest(template: "coding", name: "my-project", workspace: "/Users/me/code/my-project")))
        #expect(!result.contains { if case .createTemplate("my-project") = $0 { true } else { false } })
    }

    @Test("an agent name that is taken gets a suffix")
    func agentNameClashes() {
        let existing = LeoSetupExisting(agentNames: ["app"])
        let agent = LeoSetupAgentSpec(name: "app", folder: "/x/app", template: "coding")
        let result = writes(plan(), existing, agent: agent)
        #expect(result.last == .spawn(LeoSpawnRequest(template: "coding", name: "app-2", workspace: "/x/app")))
    }

    @Test("the spawn body carries workspace and never repo")
    func spawnBodyHasWorkspace() throws {
        let body = try LeoEnvironmentsWire.spawnBody(LeoSpawnRequest(template: "coding", name: "a", workspace: "/x/a"))
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["workspace"] as? String == "/x/a")
        #expect(object["repo"] == nil)
        let plain = try JSONSerialization.jsonObject(with: LeoEnvironmentsWire.spawnBody(LeoSpawnRequest(template: "coding"))) as? [String: Any]
        #expect(plain?["workspace"] == nil)
    }

    @Test("role descriptions don't promise read-only for harnesses whose reader has no restrictions")
    func roleTextIsNeutral() {
        #expect(LeoSetupPresets.roles.allSatisfy { !$0.useFor.lowercased().contains("read-only") })
    }

    @Test("no usable harness writes nothing")
    func nothingWithoutAHarness() {
        #expect(writes(plan([.claude: .notInstalled])).isEmpty)
    }

    @Test("writing twice against the result of the first run adds nothing new")
    func rerunIsAddOnly() {
        let first = plan()
        let templates = Dictionary(uniqueKeysWithValues: (first.useCaseTemplates + first.delegationTemplates).map { ($0.name, $0.values["harness"]?.stringValue ?? "") })
        let existing = LeoSetupExisting(
            templateHarness: templates, delegationConfigured: true, roles: Set(first.roles.map(\.name)), profiles: [first.profileName]
        )
        let again = writes(first, existing)
        #expect(again.allSatisfy { if case .kept = $0 { true } else { false } })
    }
}

struct LeoAgentNameTests {
    @Test("sanitises to lowercase [a-z0-9-] starting alphanumeric", arguments: [
        ("My Project", "my-project"), ("--weird__name!!", "weird-name"), ("Ünïcode", "n-code"), ("A.B_C", "a-b-c"),
        ("   ", "agent"), ("---", "agent"), ("9lives", "9lives"),
    ])
    func sanitises(raw: String, expected: String) {
        #expect(LeoAgentName.sanitize(raw) == expected)
    }

    @Test("passes both daemon name rules for any input")
    func alwaysValid() {
        let pattern = "^[a-z0-9][a-z0-9-]{0,63}$"
        for raw in ["", String(repeating: "x", count: 200), "😀😀", "a/b\\c", "../etc", ".hidden", "ÀÉÎ"] {
            #expect(LeoAgentName.sanitize(raw).range(of: pattern, options: .regularExpression) != nil, "\(raw)")
        }
    }

    @Test("a clash appends -2, then -3, and stays within 64 characters")
    func clashes() {
        #expect(LeoAgentName.sanitize("app", taken: ["app"]) == "app-2")
        #expect(LeoAgentName.sanitize("app", taken: ["app", "app-2"]) == "app-3")
        let long = String(repeating: "a", count: 64)
        let result = LeoAgentName.sanitize(long, taken: [long])
        #expect(result.count == 64 && result.hasSuffix("-2"))
    }
}

struct LeoOnboardingTriggerTests {
    private func show(
        live: Bool = true, agents: Int = 0, templates: Set<String> = ["assistant"], state: LeoOnboardingState = .pending,
        dev: Bool = false, forced: Bool = false
    ) -> Bool {
        LeoOnboardingTrigger.shouldShow(daemonLive: live, agentCount: agents, templateNames: templates, state: state, isDevLaunch: dev, forced: forced)
    }

    @Test func showsOnAFreshConfig() {
        #expect(show())
        #expect(show(templates: []))
    }

    @Test func waitsForALiveDaemon() {
        #expect(!show(live: false))
        #expect(!show(live: false, forced: true))
    }

    @Test func staysQuietOnceConfigured() {
        #expect(!show(agents: 1))
        #expect(!show(templates: ["assistant", "coding"]))
    }

    @Test func staysQuietOnceCompletedOrSkipped() {
        #expect(!show(state: .completed))
        #expect(!show(state: .skipped))
    }

    @Test func devLaunchesNeedForcing() {
        #expect(!show(dev: true))
        #expect(show(dev: true, forced: true))
    }

    @Test func forcingOverridesFreshnessAndState() {
        #expect(show(agents: 3, templates: ["assistant", "x"], state: .completed, forced: true))
    }
}
