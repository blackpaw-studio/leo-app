import Foundation

/// What the selection needs to know about one What's New card.
public struct LeoWhatsNewCandidate: Sendable, Equatable {
    public let id: String
    public let introducedIn: LeoAppVersion
    public let isSatisfied: Bool

    public init(id: String, introducedIn: LeoAppVersion, isSatisfied: Bool) {
        self.id = id
        self.introducedIn = introducedIn
        self.isSatisfied = isSatisfied
    }
}

/// Whether this launch is the first one on a new install, or an update to one
/// that has been used before.
public enum LeoInstallKind: Sendable, Equatable {
    case fresh, existing

    /// `stateAtLaunch` is the setup state before this launch's own setup ran.
    /// A setup that finished or was skipped earlier, or any agents or custom
    /// templates, mean the install predates this launch. `customTemplateCount`
    /// excludes the stock `assistant` template.
    public static func derive(
        stateAtLaunch: LeoOnboardingState, setupWillShow: Bool, agentCount: Int, customTemplateCount: Int
    ) -> LeoInstallKind {
        if setupWillShow { return .fresh }
        if stateAtLaunch != .pending || agentCount > 0 || customTemplateCount > 0 { return .existing }
        return .fresh
    }
}

public enum LeoWhatsNewSelection {
    /// The last release before What's New existed: an existing install with no
    /// stored version is treated as having last run this one.
    public static let legacyBaseline = LeoAppVersion("0.41.3")!

    public struct Launch: Sendable, Equatable {
        /// Ids of the cards to show; empty means no sheet.
        public let show: [String]
        /// The version to store as last seen, whether or not a sheet shows.
        public let record: LeoAppVersion
    }

    public struct Entry: Sendable, Equatable {
        public let id: String
        public let isDone: Bool
    }

    /// Cards newer than the last-seen version (and not past the running one)
    /// that the user hasn't already acted on. A fresh install sees none.
    public static func launch(
        lastSeen: LeoAppVersion?, install: LeoInstallKind, current: LeoAppVersion, cards: [LeoWhatsNewCandidate]
    ) -> Launch {
        let baseline: LeoAppVersion
        switch (lastSeen, install) {
        case (let seen?, _): baseline = seen
        case (nil, .existing): baseline = legacyBaseline
        case (nil, .fresh): return Launch(show: [], record: current)
        }
        let ids = cards.filter { $0.introducedIn > baseline && $0.introducedIn <= current && !$0.isSatisfied }.map(\.id)
        return Launch(show: ids, record: current)
    }

    /// Every card, newest first, for Help ▸ What's New.
    public static func all(_ cards: [LeoWhatsNewCandidate]) -> [Entry] {
        cards.enumerated()
            .sorted { ($0.element.introducedIn, $1.offset) > ($1.element.introducedIn, $0.offset) }
            .map { Entry(id: $0.element.id, isDone: $0.element.isSatisfied) }
    }
}
