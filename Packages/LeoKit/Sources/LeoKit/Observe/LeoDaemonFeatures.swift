import Foundation

/// The optional capabilities a daemon advertised in its `hello` (leo >=
/// 0.35). An older daemon sends none; a name this app doesn't know is
/// ignored, so a newer daemon never breaks the decode.
public struct LeoDaemonFeatures: Equatable, Sendable {
    public enum Feature: String, CaseIterable, Sendable {
        case bridgeTurns = "bridge_turns"
        case attentionReason = "attention_reason"
        case dispatchTree = "dispatch_tree"
        case agentUsage = "agent_usage"
        case agentControl = "agent_control"
        case dispatchAttach = "dispatch_attach"
        case stateSeq = "state_seq"
        case dispatchRemoved = "dispatch_removed"
        case attachDispatchPlacement = "attach_dispatch_placement"
        case dispatchPlacementLive = "dispatch_placement_live"
        case agentEnvironments = "agent_environments"
        case machineStats = "machine_stats"
        case configAPI = "config_api"
        case clientTools = "client_tools"
        case agentAppearance = "agent_appearance"
        case agentMove = "agent_move"
        case agentProgress = "agent_progress"
        case agentShell = "agent_shell"
        case agentSeen = "agent_seen"
        /// Agents keep a short brief (`agent_brief`); advertised whether or not it is switched on.
        case agentBrief = "agent_brief"
        /// A failed turn reports `errored` (with an error preview).
        case attentionTurnFailed = "attention.turn_failed"
        /// The daemon stores the sidebar sections (`GET`/`PUT /sidebar/layout`) and publishes `sidebar_layout_changed`.
        case sidebarLayout = "sidebar_layout"
        /// Appearance rules may set a `section`, and `POST /sidebar/layout/apply-rules` files ungrouped agents by them.
        case sectionRules = "section_rules"
        /// The daemon records per-turn snapshots: `GET /agents/{name}/turns`, undo, redo and `agent_turns_changed`.
        case turnSnapshots = "turn_snapshots"
    }

    public static let none = LeoDaemonFeatures([])

    public let features: Set<Feature>

    public init(_ names: [String]) {
        features = Set(names.compactMap(Feature.init(rawValue:)))
    }

    public func contains(_ feature: Feature) -> Bool { features.contains(feature) }

    /// The `agent attach` arguments that ask the daemon to put this viewer's
    /// dispatch subagents in the background (leo >= 0.41), since the sidebar
    /// shows them as rows. Empty on a daemon that doesn't advertise it, so
    /// the command stays as it was.
    public var attachPlacementArguments: [String] {
        contains(.attachDispatchPlacement) ? ["--dispatch-placement", "background"] : []
    }
}

/// Features stamped with the host whose daemon advertised them. The stamp
/// travels with the features from the feed connection that received the
/// hello, so a consumer never has to guess which host they came from (the
/// selection can change before the feed's reset lands).
public struct LeoHostFeatures: Equatable, Sendable {
    public static let none = LeoHostFeatures(host: nil, features: .none)

    public let host: LeoHostID?
    public let features: LeoDaemonFeatures

    public init(host: LeoHostID?, features: LeoDaemonFeatures) {
        self.host = host
        self.features = features
    }

    /// These features as they apply to a command aimed at `target`. Another
    /// host's leo may be older, so it gets none.
    public func applying(to target: LeoHostID) -> LeoDaemonFeatures {
        target == host ? features : .none
    }
}
