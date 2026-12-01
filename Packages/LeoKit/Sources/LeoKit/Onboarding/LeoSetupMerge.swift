import Foundation

/// What the daemon already holds, as far as setup's add-only merge cares.
public struct LeoSetupExisting: Equatable, Sendable {
    /// Template name → its harness (empty when it can't be told).
    public var templateHarness: [String: String]
    public var agentNames: Set<String>
    public var delegationConfigured: Bool
    /// Declared delegation roles and profile names.
    public var roles: Set<String>
    public var profiles: Set<String>
    /// Templates a previous setup created whose values write never succeeded
    /// (the app persists them from `LeoSetupOutcome.pendingValues(from:)`). The
    /// merge finishes these instead of keeping them; any other existing template is kept as is.
    public var pendingValues: Set<String>

    public static let empty = LeoSetupExisting()

    public init(
        templateHarness: [String: String] = [:], agentNames: Set<String> = [], delegationConfigured: Bool = false,
        roles: Set<String> = [], profiles: Set<String> = [], pendingValues: Set<String> = []
    ) {
        self.templateHarness = templateHarness
        self.agentNames = agentNames
        self.delegationConfigured = delegationConfigured
        self.roles = roles
        self.profiles = profiles
        self.pendingValues = pendingValues
    }

    public init(templates: [LeoConfigItem], agentNames: Set<String>, delegation: LeoDelegationDocument?, pendingValues: Set<String> = []) {
        let harnesses = templates.map { item -> (String, String) in
            let set = item.values["harness"]?.stringValue ?? ""
            return (item.name, set.isEmpty ? (item.effectiveHarness ?? "") : set)
        }
        self.init(
            templateHarness: Dictionary(harnesses, uniquingKeysWith: { _, last in last }), agentNames: agentNames,
            delegationConfigured: delegation?.configured ?? false,
            roles: Set(delegation?.roles.filter(\.declared).map(\.name) ?? []),
            profiles: Set(delegation?.profiles.map(\.name) ?? []), pendingValues: pendingValues
        )
    }
}

/// The agent the user chose in step 5: a folder, a name and the template to run it with.
public struct LeoSetupAgentSpec: Equatable, Sendable {
    public let name: String
    public let folder: String
    public let template: String

    public init(name: String, folder: String, template: String) {
        self.name = name
        self.folder = folder
        self.template = template
    }
}

/// Something setup leaves alone, and why: shown in the review summary.
public struct LeoSetupKept: Equatable, Sendable {
    public let item: String
    public let reason: String

    public init(item: String, reason: String) {
        self.item = item
        self.reason = reason
    }
}

/// One step of setup. `LeoSetupExecutor` runs them in phase order.
public enum LeoSetupWrite: Equatable, Sendable {
    /// `POST` with the name only; the daemon rejects values on an add.
    case createTemplate(String)
    /// `PUT` of a created template's values, its own item so a failure retries alone.
    case setTemplateValues(name: String, values: [String: LeoConfigValue])
    /// On a machine with no `delegation:` block the daemon creates it and makes this profile active.
    case addProfile(String)
    case addRole(name: String, template: String)
    case setCell(profile: String, role: String, target: LeoDelegationTarget)
    case setRoleUseFor(role: String, text: String)
    case spawn(LeoSpawnRequest)
    case kept(LeoSetupKept)

    public enum Phase: Int, Sendable { case templates, delegation, spawn, kept }

    public var phase: Phase {
        switch self {
        case .createTemplate, .setTemplateValues: .templates
        case .addProfile, .addRole, .setCell, .setRoleUseFor: .delegation
        case .spawn: .spawn
        case .kept: .kept
        }
    }

    var isTemplateWrite: Bool { phase == .templates }
}

/// Merges a plan into what exists. Add-only: an existing template, role,
/// profile or agent name is never written, only reported as kept.
public func leoSetupWrites(plan: LeoSetupPlan, existing: LeoSetupExisting, agent: LeoSetupAgentSpec? = nil) -> [LeoSetupWrite] {
    guard plan.primary != nil else { return [] }
    var builder = LeoSetupMergeBuilder(plan: plan, existing: existing)
    builder.addTemplates()
    builder.addAgent(agent)
    builder.addDelegation()
    builder.addSpawn()
    return builder.writes
}

private struct LeoSetupMergeBuilder {
    let plan: LeoSetupPlan
    let existing: LeoSetupExisting
    private(set) var writes: [LeoSetupWrite] = []
    private var agentWrites: [LeoSetupWrite] = []

    init(plan: LeoSetupPlan, existing: LeoSetupExisting) {
        self.plan = plan
        self.existing = existing
    }

    mutating func addTemplates() {
        for spec in plan.useCaseTemplates + plan.delegationTemplates {
            if existing.templateHarness[spec.name] != nil, existing.pendingValues.contains(spec.name) {
                if !spec.values.isEmpty { writes.append(.setTemplateValues(name: spec.name, values: spec.values)) }
            } else if existing.templateHarness[spec.name] != nil {
                writes.append(.kept(LeoSetupKept(item: spec.name, reason: "template already exists")))
            } else {
                writes.append(.createTemplate(spec.name))
                if !spec.values.isEmpty { writes.append(.setTemplateValues(name: spec.name, values: spec.values)) }
            }
        }
    }

    /// The agent runs from the chosen template with the folder as its
    /// `workspace`; a spawn's `repo` is `owner/repo` or a bare name, never a path.
    mutating func addAgent(_ agent: LeoSetupAgentSpec?) {
        guard let agent else { return }
        let name = LeoAgentName.sanitize(agent.name, taken: existing.agentNames)
        agentWrites = [.spawn(LeoSpawnRequest(template: agent.template, name: name, workspace: agent.folder))]
    }

    mutating func addDelegation() {
        guard !plan.cells.isEmpty else { return }
        let profile = plan.profileName
        let isProfileNew = !existing.profiles.contains(profile)
        if isProfileNew {
            writes.append(.addProfile(profile))
        } else {
            writes.append(.kept(LeoSetupKept(item: profile, reason: "profile already exists")))
        }
        addRoles()
        guard isProfileNew else { return }
        for cell in plan.cells {
            writes.append(.setCell(profile: profile, role: cell.role, target: target(for: cell)))
        }
    }

    mutating func addSpawn() {
        writes.append(contentsOf: agentWrites)
    }

    private mutating func addRoles() {
        for cell in plan.cells {
            if existing.roles.contains(cell.role) {
                writes.append(.kept(LeoSetupKept(item: cell.role, reason: "role already exists")))
                continue
            }
            writes.append(.addRole(name: cell.role, template: cell.template))
            if let spec = plan.roles.first(where: { $0.name == cell.role }) {
                writes.append(.setRoleUseFor(role: cell.role, text: spec.useFor))
            }
        }
    }

    /// The cell's target. A kept template on another harness can't take our
    /// model or effort (the daemon validates them against the template's harness), so
    /// the cell inherits the template's own and the summary says so.
    private mutating func target(for cell: LeoRoleCellSpec) -> LeoDelegationTarget {
        let expected = plan.delegationTemplates.first { $0.name == cell.template }?.values["harness"]?.stringValue
        let actual = existing.templateHarness[cell.template] ?? ""
        guard let expected, !actual.isEmpty, actual != expected else {
            return LeoDelegationTarget(template: cell.template, model: cell.model, effort: cell.effort)
        }
        writes.append(.kept(LeoSetupKept(
            item: cell.role, reason: "\(cell.template) already exists on \(actual), so its model and effort are left to the template"
        )))
        return LeoDelegationTarget(template: cell.template)
    }
}

/// Agent names that satisfy both the daemon's `ValidName` and the stricter chat rule.
public enum LeoAgentName {
    public static let maxLength = 64
    public static let fallback = "agent"

    /// Lowercase `[a-z0-9-]`, starting alphanumeric, at most 64 characters.
    /// A name in `taken` gets `-2`, `-3`, … appended.
    public static func sanitize(_ raw: String, taken: Set<String> = []) -> String {
        let base = clean(raw)
        guard taken.contains(base) else { return base }
        var counter = 2
        while true {
            let suffix = "-\(counter)"
            let candidate = clean(String(base.prefix(maxLength - suffix.count))) + suffix
            if !taken.contains(candidate) { return candidate }
            counter += 1
        }
    }

    private static func clean(_ raw: String) -> String {
        var result = ""
        for scalar in raw.lowercased().unicodeScalars {
            let isAllowed = scalar.isASCII && (CharacterSet.lowercaseLetters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar))
            if isAllowed {
                result.unicodeScalars.append(scalar)
            } else if !result.hasSuffix("-") {
                result.append("-")
            }
        }
        let trimmed = String(result.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(maxLength))
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? fallback : trimmed
    }
}

/// Whether first-run setup has been finished, skipped or neither.
public enum LeoOnboardingState: String, Sendable {
    case pending, completed, skipped
}

public enum LeoOnboardingTrigger {
    /// Setup shows on a live daemon whose config is fresh (no agents, no
    /// templates but `assistant`) and that the user hasn't finished or skipped.
    /// Dev launches (DEBUG, `LEO_SOCKET_PATH`) stay quiet unless `forced`,
    /// which also overrides freshness and state but never a missing daemon.
    public static func shouldShow(
        daemonLive: Bool, agentCount: Int, templateNames: Set<String>, state: LeoOnboardingState, isDevLaunch: Bool, forced: Bool
    ) -> Bool {
        guard daemonLive else { return false }
        if forced { return true }
        let isFresh = agentCount == 0 && templateNames.isSubset(of: ["assistant"])
        return isFresh && state == .pending && !isDevLaunch
    }
}
