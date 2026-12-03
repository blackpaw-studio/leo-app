import Foundation

/// A coding-agent CLI Leo can run, in rank order (best first).
public enum LeoHarness: String, CaseIterable, Hashable, Sendable {
    case claude, codex, opencode, pi, antigravity

    /// The binary the app looks for: Antigravity's is `agy`.
    public var binary: String { self == .antigravity ? "agy" : rawValue }

    /// The name a template's `harness` field takes.
    public var configName: String { rawValue }

    fileprivate var rank: Int { Self.allCases.firstIndex(of: self) ?? Self.allCases.count }
}

/// What the app learned about one harness on this machine.
public enum LeoHarnessStatus: Equatable, Sendable {
    case ready(version: String?)
    case notSignedIn(version: String?)
    case notInstalled
    /// Installed, but its sign-in state can't be probed. It counts as usable.
    case unknown(version: String?)

    public var isUsable: Bool {
        switch self {
        case .ready, .unknown: true
        case .notSignedIn, .notInstalled: false
        }
    }

    /// On this Mac at all, signed in or not. Setup never waits on a sign-in, so
    /// an installed harness can anchor the plan; only a missing one cannot.
    public var isInstalled: Bool {
        if case .notInstalled = self { false } else { true }
    }

    fileprivate var isReady: Bool {
        if case .ready = self { true } else { false }
    }
}

public enum LeoSetupTier: String, CaseIterable, Sendable {
    case economy, balanced, max

    public var profileName: String { self == .max ? "max" : rawValue }
}

public enum LeoUseCase: String, CaseIterable, Sendable {
    case coding, assistant, background
}

/// A template to create: its name and the values a `PUT` sets after the add.
public struct LeoTemplateSpec: Equatable, Sendable {
    public let name: String
    public let values: [String: LeoConfigValue]

    public init(name: String, values: [String: LeoConfigValue]) {
        self.name = name
        self.values = values
    }
}

public struct LeoRoleSpec: Equatable, Sendable {
    public let name: String
    public let useFor: String

    public init(name: String, useFor: String) {
        self.name = name
        self.useFor = useFor
    }
}

/// One profile × role cell. An empty `model` inherits the CLI's default.
public struct LeoRoleCellSpec: Equatable, Sendable {
    public let role: String
    public let template: String
    public let model: String
    public let effort: String

    public init(role: String, template: String, model: String, effort: String) {
        self.role = role
        self.template = template
        self.model = model
        self.effort = effort
    }
}

/// Everything setup would write, before it is merged with what exists.
public struct LeoSetupPlan: Equatable, Sendable {
    /// Best usable harness, and the second-best *Ready* one (never Unknown); nil when there is none.
    public let primary: LeoHarness?
    public let secondary: LeoHarness?
    public let useCaseTemplates: [LeoTemplateSpec]
    public let delegationTemplates: [LeoTemplateSpec]
    public let roles: [LeoRoleSpec]
    public let profileName: String
    public let cells: [LeoRoleCellSpec]

    public init(
        primary: LeoHarness?, secondary: LeoHarness?, useCaseTemplates: [LeoTemplateSpec],
        delegationTemplates: [LeoTemplateSpec], roles: [LeoRoleSpec], profileName: String, cells: [LeoRoleCellSpec]
    ) {
        self.primary = primary
        self.secondary = secondary
        self.useCaseTemplates = useCaseTemplates
        self.delegationTemplates = delegationTemplates
        self.roles = roles
        self.profileName = profileName
        self.cells = cells
    }
}

/// The constant tables behind `leoSetupPlan`.
public enum LeoSetupPresets {
    public static let roles: [LeoRoleSpec] = [
        LeoRoleSpec(name: "explore", useFor: "Searching and reading a codebase to answer questions."),
        LeoRoleSpec(name: "plan", useFor: "Designing an approach and breaking work into steps."),
        LeoRoleSpec(name: "implement", useFor: "Writing code and tests to a plan."),
        LeoRoleSpec(name: "review", useFor: "Reviewing a change for bugs and risks."),
    ]

    /// Fixed names for the three use-case templates.
    static func templateName(for useCase: LeoUseCase) -> String { useCase.rawValue }

    static func readerName(_ harness: LeoHarness) -> String { "leo-\(harness.rawValue)-reader" }
    static func workerName(_ harness: LeoHarness) -> String { "leo-\(harness.rawValue)-worker" }
}

/// Harnesses setup can plan around, best first: Ready, then Unknown, then
/// installed but signed out (the person can sign in later), each by rank.
func leoUsableHarnesses(_ statuses: [LeoHarness: LeoHarnessStatus]) -> [LeoHarness] {
    func tier(_ harness: LeoHarness) -> Int {
        guard let status = statuses[harness] else { return 3 }
        return status.isReady ? 0 : status.isUsable ? 1 : 2
    }
    return statuses.filter { $0.value.isInstalled }.keys.sorted { lhs, rhs in
        tier(lhs) != tier(rhs) ? tier(lhs) < tier(rhs) : lhs.rank < rhs.rank
    }
}

/// Derives the templates, roles and profile setup would create. Pure data:
/// `leoSetupWrites` decides what of it is new.
public func leoSetupPlan(
    statuses: [LeoHarness: LeoHarnessStatus], tier: LeoSetupTier, useCases: Set<LeoUseCase>,
    leoHome: String = "~/.leo"
) -> LeoSetupPlan {
    let usable = leoUsableHarnesses(statuses)
    guard let primary = usable.first else {
        return LeoSetupPlan(
            primary: nil, secondary: nil, useCaseTemplates: [], delegationTemplates: [], roles: [],
            profileName: tier.profileName, cells: []
        )
    }
    // Review's second opinion must come from a harness known to be signed in; otherwise the primary reviews.
    let secondary = usable.dropFirst().first { statuses[$0]?.isReady == true }
    let cells = LeoSetupCells.cells(tier: tier, primary: primary, secondary: secondary)
    let usedTemplates = Set(cells.map(\.template))
    let delegationTemplates = usable.flatMap { harness in
        [
            LeoTemplateSpec(name: LeoSetupPresets.readerName(harness), values: LeoSetupTemplates.reader(harness)),
            LeoTemplateSpec(name: LeoSetupPresets.workerName(harness), values: LeoSetupTemplates.worker(harness)),
        ]
    }.filter { usedTemplates.contains($0.name) }
    return LeoSetupPlan(
        primary: primary, secondary: secondary,
        useCaseTemplates: LeoUseCase.allCases.filter(useCases.contains).map {
            LeoTemplateSpec(name: LeoSetupPresets.templateName(for: $0), values: LeoSetupTemplates.useCase($0, harness: primary, leoHome: leoHome))
        },
        delegationTemplates: delegationTemplates, roles: LeoSetupPresets.roles,
        profileName: tier.profileName, cells: cells
    )
}
