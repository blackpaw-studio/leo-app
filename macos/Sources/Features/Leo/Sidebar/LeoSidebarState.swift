import Foundation
import LeoKit

struct LeoAgentRow: Identifiable, Equatable, Sendable {
    typealias Activity = LeoActivity
    typealias ID = LeoAgentID

    let host: LeoHostID
    let name: String
    /// What the user reads: the daemon's `display_name`, else `name`.
    /// `name` stays the identifier for API calls, keys and matching.
    let displayName: String
    let template: String?
    let status: LeoAgentStatus
    let activity: Activity
    let actionDetail: String?
    let workspace: String?
    let repo: String?
    /// The worktree branch, when the agent has one (plugins read it as `branch`).
    let branch: String?
    /// The attention badge, overlaid by `LeoSidebarFeed` at emission time
    /// from `LeoAttentionReducer` (never stored on the feed's own rows).
    let attention: LeoAttentionBadge?
    /// Why the agent needs input, overlaid with `attention` (B-258). Nil
    /// unless the badge is needs_input and the daemon gave a reason.
    let attentionReason: LeoAttentionReason?
    /// The list's `started_at`: which incarnation this row is (D-074).
    let startedAt: String?
    /// Last-active time and task from a `/state` snapshot of this very
    /// incarnation, overlaid by `LeoSidebarFeed` at emission time.
    let metadata: LeoAgentMetadata?
    /// The agent's last turn, overlaid by `LeoSidebarFeed` at emission time
    /// (B-259); nil unless the daemon advertised `bridge_turns`.
    let lastTurn: LeoTurnPreview?
    /// A compaction in progress, overlaid at emission time from the
    /// `agent_compaction` events (B-261); nil otherwise.
    let compaction: LeoRowCompaction?
    /// From the list: whether a message wakes this agent while it is
    /// stopped (B-262 allows Send for such a row).
    let wakeOnMessage: Bool?
    /// The effective named environments (B-283), overlaid at emission time;
    /// nil unless the daemon advertised `agent_environments`.
    let environments: LeoAgentEnvironments?
    /// The resolved emoji and color, overlaid at emission time; nil unless
    /// the daemon advertised `agent_appearance` and something is set.
    let appearance: LeoAgentAppearance?
    /// The host this agent was moved to (B-324); the row is its dormant
    /// record here. `movedAt` is the list's RFC 3339 time, if it sent one.
    let movedTo: String?
    let movedAt: String?
    /// The agent's advertised tasks with their ETAs, overlaid at emission
    /// time; empty unless the daemon advertised `agent_progress`.
    let tasks: LeoRowTasks
    /// The harness running the agent (claude, codex, …), overlaid at
    /// emission time from `/state`; nil when it reported none.
    let harness: String?
    /// The agent's configured model (`/agents/list`); nil from daemons that omit it.
    let model: String?
    /// The list's `spawned_at`: first spawn, surviving restarts (Section Sort's Created order); nil from older daemons.
    let spawnedAt: String?
    /// The committed live attention signal (state, reason, preview, daemon
    /// time), overlaid with `attention`; the inbox derives from it.
    let attentionSignal: LeoAttentionSignal?
    /// The daemon boot `attentionSignal`'s revision belongs to (the feed's
    /// reducer boot id); nil off a live feed or before the first hello.
    let attentionBootID: String?
    /// The agent's own summary of its work, overlaid at emission time; nil
    /// unless the daemon advertised `agent_brief` and the agent has one.
    let brief: LeoAgentBrief?

    init(
        host: LeoHostID, name: String, displayName: String? = nil, template: String?, status: LeoAgentStatus, activity: Activity, actionDetail: String?,
        workspace: String? = nil, repo: String? = nil, branch: String? = nil, attention: LeoAttentionBadge? = nil, attentionReason: LeoAttentionReason? = nil,
        startedAt: String? = nil, metadata: LeoAgentMetadata? = nil,
        lastTurn: LeoTurnPreview? = nil, compaction: LeoRowCompaction? = nil, wakeOnMessage: Bool? = nil,
        environments: LeoAgentEnvironments? = nil, appearance: LeoAgentAppearance? = nil,
        movedTo: String? = nil, movedAt: String? = nil, tasks: LeoRowTasks = .none,
        harness: String? = nil, model: String? = nil, spawnedAt: String? = nil, attentionSignal: LeoAttentionSignal? = nil, attentionBootID: String? = nil, brief: LeoAgentBrief? = nil
    ) {
        self.host = host
        self.name = name
        self.displayName = LeoAgentDisplayName.resolve(displayName: displayName, name: name)
        self.template = template
        self.status = status
        self.activity = activity
        self.actionDetail = actionDetail
        self.workspace = workspace
        self.repo = repo
        self.branch = branch
        self.attention = attention
        self.attentionReason = attentionReason
        self.startedAt = startedAt
        self.metadata = metadata
        self.lastTurn = lastTurn
        self.compaction = compaction
        self.wakeOnMessage = wakeOnMessage
        self.environments = environments
        self.appearance = appearance
        self.movedTo = movedTo
        self.movedAt = movedAt
        self.tasks = tasks
        self.harness = harness
        self.model = model
        self.spawnedAt = spawnedAt
        self.attentionSignal = attentionSignal
        self.attentionBootID = attentionBootID
        self.brief = brief
    }

    func withAttention(_ attention: LeoAttentionBadge?, reason: LeoAttentionReason? = nil, signal: LeoAttentionSignal? = nil, bootID: String? = nil) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: reason, startedAt: startedAt,
            metadata: metadata, lastTurn: lastTurn, compaction: compaction, wakeOnMessage: wakeOnMessage,
            environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: signal, attentionBootID: bootID, brief: brief
        )
    }

    func withMetadata(_ metadata: LeoAgentMetadata?) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction, wakeOnMessage: wakeOnMessage,
            environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    func withLastTurn(_ lastTurn: LeoTurnPreview?) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction, wakeOnMessage: wakeOnMessage,
            environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    func withCompaction(_ compaction: LeoRowCompaction?) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction, wakeOnMessage: wakeOnMessage,
            environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    func withEnvironments(_ environments: LeoAgentEnvironments?) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction,
            wakeOnMessage: wakeOnMessage, environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    func withAppearance(_ appearance: LeoAgentAppearance?) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction,
            wakeOnMessage: wakeOnMessage, environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    func withTasks(_ tasks: LeoRowTasks) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction,
            wakeOnMessage: wakeOnMessage, environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    func withHarness(_ harness: String?) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction,
            wakeOnMessage: wakeOnMessage, environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks,
            harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    func withBrief(_ brief: LeoAgentBrief?) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction,
            wakeOnMessage: wakeOnMessage, environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    func withDisplayName(_ displayName: String?) -> LeoAgentRow {
        LeoAgentRow(
            host: host, name: name, displayName: displayName, template: template, status: status, activity: activity, actionDetail: actionDetail,
            workspace: workspace, repo: repo, branch: branch, attention: attention, attentionReason: attentionReason,
            startedAt: startedAt, metadata: metadata, lastTurn: lastTurn, compaction: compaction,
            wakeOnMessage: wakeOnMessage, environments: environments, appearance: appearance, movedTo: movedTo, movedAt: movedAt, tasks: tasks, harness: harness, model: model, spawnedAt: spawnedAt, attentionSignal: attentionSignal, attentionBootID: attentionBootID, brief: brief
        )
    }

    var id: ID { ID(host: host, name: name) }
    var identity: LeoAgentIdentity { LeoAgentIdentity(host: host, name: name, workspace: workspace, repo: repo, displayName: displayName) }
}

enum LeoConnectivity: Equatable, Sendable {
    case loading
    case connected
    case failed(message: String)
    /// A live connection dropped (stream end, tunnel exit, failed wake
    /// check): rows stay, dimmed and inert, until the user's Retry lands a
    /// fresh list (D-061). `reason` is raw; it's sanitized when rendered.
    /// `isRetrying` while that Retry is in flight.
    case disconnected(reason: String, isRetrying: Bool)

    var isDisconnected: Bool {
        if case .disconnected = self { true } else { false }
    }

    /// The machine can't be reached (failed, or a live connection
    /// dropped): its section folds to a card, so its rows aren't there
    /// to see or act on.
    var isOffline: Bool {
        switch self {
        case .failed, .disconnected: true
        case .loading, .connected: false
        }
    }
}

struct LeoSidebarSnapshot: Equatable, Sendable {
    let rows: [LeoAgentRow]
    let connectivity: LeoConnectivity
    let generation: Int
    let listRefreshSucceeded: Bool
    /// Agents on this host needing attention that focus hasn't acknowledged
    /// -- the Dock badge count. Overlaid at emission time, like row badges.
    let attentionCount: Int
    /// Live dispatches nested under each agent row, by agent name (B-257).
    /// Overlaid at emission time from `LeoDispatchTree`; empty unless the
    /// daemon advertised `dispatch_tree` and the connection is live.
    let dispatchChildren: [String: [LeoDispatchNode]]
    /// What the connected daemon advertised on its hello (B-262 reads
    /// `agent_control`); `.none` while disconnected. Set last, at emission
    /// time, by `advertising(_:)`.
    let advertised: LeoHostFeatures
    var features: LeoDaemonFeatures { advertised.features }

    init(
        rows: [LeoAgentRow], connectivity: LeoConnectivity, generation: Int, listRefreshSucceeded: Bool = false, attentionCount: Int = 0,
        dispatchChildren: [String: [LeoDispatchNode]] = [:], features: LeoDaemonFeatures = .none, featuresHost: LeoHostID? = nil
    ) {
        advertised = LeoHostFeatures(host: featuresHost, features: features)
        self.rows = rows
        self.connectivity = connectivity
        self.generation = generation
        self.listRefreshSucceeded = listRefreshSucceeded
        self.attentionCount = attentionCount
        self.dispatchChildren = dispatchChildren
    }

    /// A copy carrying what the connected daemon advertised (none while disconnected).
    func advertising(_ advertised: LeoHostFeatures) -> LeoSidebarSnapshot {
        let shown = connectivity.isDisconnected ? LeoHostFeatures.none : advertised
        return LeoSidebarSnapshot(
            rows: rows, connectivity: connectivity, generation: generation, listRefreshSucceeded: listRefreshSucceeded,
            attentionCount: attentionCount, dispatchChildren: dispatchChildren, features: shown.features, featuresHost: shown.host
        )
    }

    /// Returns a copy with `rows` replaced and `connectivity`/`generation`
    /// carried over from `self` explicitly. `listRefreshSucceeded` has no
    /// default here on purpose -- every reconstruction site (list refresh,
    /// activity overlay, activity-state fetch) has a different right answer
    /// for it, and `LeoSidebarSnapshot`'s own memberwise `init` silently
    /// defaulting it to `false` is exactly what caused a list refresh's
    /// `true` to be lost by a later same-refresh reconstruction. Forcing
    /// callers to state it keeps that from recurring.
    func replacingRows(_ rows: [LeoAgentRow], listRefreshSucceeded: Bool) -> LeoSidebarSnapshot {
        LeoSidebarSnapshot(
            rows: rows, connectivity: connectivity, generation: generation, listRefreshSucceeded: listRefreshSucceeded,
            dispatchChildren: dispatchChildren
        )
    }
}

/// Where a sidebar attach goes: the window's content area (a click,
/// Return), or a new window (⌘-click, ⌥-double-click, Open in New
/// Window). An agent already on screen is focused either way (B-055).
enum AttachDisposition: Sendable { case content, newWindow }

struct LeoSidebarActivity: Equatable, Sendable {
    let activity: LeoAgentRow.Activity
    let detail: String?
}
