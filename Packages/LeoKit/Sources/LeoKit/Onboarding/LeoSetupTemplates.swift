import Foundation

/// Template values for each preset. Only keys the daemon accepts are used, and
/// only values every supported CLI version takes (see the onboarding plan, F3/F5).
enum LeoSetupTemplates {
    static func useCase(_ useCase: LeoUseCase, harness: LeoHarness, leoHome: String) -> [String: LeoConfigValue] {
        var values = base(harness)
        switch useCase {
        case .coding:
            values.merge(options(workerOptions(harness))) { $1 }
        case .assistant:
            values["workspace"] = .string("\(leoHome)/workspace")
            if harness == .claude { values.merge(options(["remote_control": .bool(true)])) { $1 } }
        case .background:
            values["idle_suspend_after"] = .string("1h")
            if harness == .claude { values.merge(options(["permission_mode": .string("acceptEdits")])) { $1 } }
        }
        return values
    }

    /// Serves explore, plan and review: it must not write.
    static func reader(_ harness: LeoHarness) -> [String: LeoConfigValue] {
        var values = base(harness)
        values.merge(options(readerOptions(harness))) { $1 }
        return values
    }

    /// Serves implement: the same options as the coding template.
    static func worker(_ harness: LeoHarness) -> [String: LeoConfigValue] {
        var values = base(harness)
        values.merge(options(workerOptions(harness))) { $1 }
        return values
    }

    /// The harness and, for claude only, a model alias; other CLIs keep their own default.
    private static func base(_ harness: LeoHarness) -> [String: LeoConfigValue] {
        var values: [String: LeoConfigValue] = ["harness": .string(harness.configName)]
        if harness == .claude { values["model"] = .string("sonnet") }
        return values
    }

    private static func options(_ entries: [String: LeoConfigValue]) -> [String: LeoConfigValue] {
        entries.isEmpty ? [:] : ["harness_options": .object(entries)]
    }

    private static func workerOptions(_ harness: LeoHarness) -> [String: LeoConfigValue] {
        switch harness {
        case .claude: ["permission_mode": .string("acceptEdits")]
        case .codex: ["permission_mode": .string("approve-for-me")]
        case .opencode, .pi, .antigravity: [:]
        }
    }

    private static func readerOptions(_ harness: LeoHarness) -> [String: LeoConfigValue] {
        switch harness {
        case .claude:
            [
                "permission_mode": .string("dontAsk"),
                "disallowed_tools": .list([.string("Edit"), .string("Write"), .string("NotebookEdit")]),
            ]
        case .codex: ["permission_mode": .string("read-only")]
        case .opencode, .pi, .antigravity: [:]
        }
    }
}

/// The role cells of each tier.
enum LeoSetupCells {
    /// Claude's model and effort, then every other harness's effort, per role.
    private struct Row {
        let claudeModel: String
        let claudeEffort: String
        let otherEffort: String
    }

    private static let table: [LeoSetupTier: [String: Row]] = [
        .economy: [
            "explore": Row(claudeModel: "haiku", claudeEffort: "low", otherEffort: "low"),
            "plan": Row(claudeModel: "sonnet", claudeEffort: "medium", otherEffort: "medium"),
            "implement": Row(claudeModel: "sonnet", claudeEffort: "medium", otherEffort: "medium"),
            "review": Row(claudeModel: "sonnet", claudeEffort: "low", otherEffort: "low"),
        ],
        .balanced: [
            "explore": Row(claudeModel: "haiku", claudeEffort: "medium", otherEffort: "low"),
            "plan": Row(claudeModel: "opus", claudeEffort: "high", otherEffort: "high"),
            "implement": Row(claudeModel: "sonnet", claudeEffort: "high", otherEffort: "medium"),
            "review": Row(claudeModel: "sonnet", claudeEffort: "high", otherEffort: "high"),
        ],
        .max: [
            "explore": Row(claudeModel: "sonnet", claudeEffort: "medium", otherEffort: "medium"),
            "plan": Row(claudeModel: "opus", claudeEffort: "xhigh", otherEffort: "xhigh"),
            "implement": Row(claudeModel: "opus", claudeEffort: "high", otherEffort: "high"),
            "review": Row(claudeModel: "opus", claudeEffort: "xhigh", otherEffort: "xhigh"),
        ],
    ]

    /// Explore, plan and implement use the primary harness; review prefers the
    /// secondary, so a second opinion comes from a different model.
    static func cells(tier: LeoSetupTier, primary: LeoHarness, secondary: LeoHarness?) -> [LeoRoleCellSpec] {
        let rows = table[tier] ?? [:]
        return LeoSetupPresets.roles.compactMap { role in
            guard let row = rows[role.name] else { return nil }
            let harness = role.name == "review" ? (secondary ?? primary) : primary
            let template = role.name == "implement" ? LeoSetupPresets.workerName(harness) : LeoSetupPresets.readerName(harness)
            let isClaude = harness == .claude
            return LeoRoleCellSpec(
                role: role.name, template: template, model: isClaude ? row.claudeModel : "",
                effort: isClaude ? row.claudeEffort : row.otherEffort
            )
        }
    }
}
