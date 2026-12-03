import Foundation
import LeoKit

/// What an agent row says: the state's symbol column, the name, an optional
/// detail line, and the last-active time (or a state word) trailing the
/// name. Pure value; the views only draw it.
struct LeoAgentRowPresentation: Equatable {
    /// The one string on line 2, in precedence order (first present wins).
    /// The last case always has text, so the line is never blank.
    enum Detail: Equatable {
        /// Why the agent needs input: "Bash: rm -rf build".
        case attention(String)
        /// The row's last failed-action message (drawn red).
        case error(String)
        /// A named-environment config problem (B-283), drawn plain orange.
        case warning(String)
        /// The primary task's line: its title, "<title> and N more", the stale
        /// wording, or "Failed: <title>".
        case progress(String)
        case task(String)
        /// The running tool's name only.
        case tool(String)
        /// The agent's own brief status: what it is doing or waiting on.
        case brief(String)
        /// The last turn's preview ("Interrupted: …" when aborted).
        case turnPreview(String)
        /// "claude · $0.42": the template and the session's cost.
        case fallback(String)

        /// Lines the row may spend on this detail: only an error wraps (B-351).
        var maxLines: Int {
            if case .error = self { Self.errorLineLimit } else { 1 }
        }

        static let errorLineLimit = 2

        var text: String {
            switch self {
            case .attention(let text), .error(let text), .warning(let text), .progress(let text), .task(let text), .tool(let text), .brief(let text), .turnPreview(let text), .fallback(let text):
                text
            }
        }
    }

    /// The task bar's kinds, drawn by the toolbar capsule, the popover and
    /// the task list (the row itself draws an indicator, see `task`).
    enum Progress {
        enum Kind: Equatable {
            /// A running task with a percent, 0...100.
            case determinate(Double)
            case indeterminate
            /// Running, but quiet for too long: drawn dimmed.
            case stale(Double?)
            case failed
            case succeeded
            case cancelled

            /// 0...1, or nil for a still (indeterminate or empty) bar.
            var fraction: Double? {
                switch self {
                case .determinate(let percent): percent / 100
                case .stale(let percent): percent.map { $0 / 100 }
                case .failed, .succeeded: 1
                case .indeterminate, .cancelled: nil
                }
            }

            init(_ task: LeoAgentTask) {
                switch task.state {
                case .failed: self = .failed
                case .succeeded: self = .succeeded
                case .cancelled: self = .cancelled
                case .running:
                    if task.stale {
                        self = .stale(task.mode == .determinate ? task.percent : nil)
                    } else if task.mode == .determinate, let percent = task.percent {
                        self = .determinate(percent)
                    } else {
                        self = .indeterminate
                    }
                }
            }
        }
    }

    let state: LeoAgentRowState
    let detail: Detail
    /// The trailing indicator, text and spoken value for the agent's tasks.
    /// Nil when the agent has no task, or needs the user (attention wins).
    let task: LeoTaskRowSummary?
    /// The task text is "Failed: <title>" (it draws red).
    private let isTaskFailure: Bool
    /// "5m": when the agent was last active; nil without a clock or a time.
    let lastActive: String?
    /// `lastActive` as VoiceOver says it ("last active 5 minutes ago").
    let lastActiveSpoken: String?
    /// The row's hover: the template, then the usage numbers. May be empty.
    let help: String
    /// The agent's emoji, drawn before the name; nil when none is set.
    let leadingEmoji: String?
    /// The leading color bar's palette color; nil leaves the slot blank.
    let barColor: LeoAppearanceColor?
    /// An idle row is one line, except when the agent's brief has a status:
    /// then the status is its second line, so only such rows grow.
    private let showsIdleBrief: Bool

    /// What the fallback says when there is neither a template nor any spend.
    static let emptyFallback = "No activity yet"

    /// `now` dates the "last active" label; without it (no clock yet) the
    /// row has no time. Metadata the daemon didn't report adds nothing.
    init(
        row: LeoAgentRow, error: String?, moveStage: String? = nil, now: Date? = nil,
        timeZone: TimeZone = .current, locale: Locale = .current, inWorkingSection: Bool = false
    ) {
        let resolved = LeoAgentRowState(row: row, error: error, inWorkingSection: inWorkingSection)
        let template = row.template.flatMap { $0.isEmpty ? nil : $0 }
        let usage = row.metadata?.usage.flatMap { LeoUsageFormat.isEmpty($0) ? nil : $0 }
        let summary = Self.taskSummary(row: row, agentIsInError: resolved.state == .error, now: now)
        task = summary
        isTaskFailure = summary != nil && row.tasks.primary?.state == .failed
        detail = Self.detail(row: row, error: error, moveStage: moveStage, template: template, usage: usage, progress: summary?.detail)
        if case .warning = detail { state = resolved.showingWarning() } else { state = resolved }
        if case .brief = detail, state.state == .idle { showsIdleBrief = true } else { showsIdleBrief = false }
        let active = Self.lastActive(row.metadata, now: now)
        lastActive = active.map { LeoRelativeTime.label(since: $0.date, now: $0.now, timeZone: timeZone, locale: locale) }
        lastActiveSpoken = active.map { LeoRelativeTime.spokenLabel(since: $0.date, now: $0.now, timeZone: timeZone, locale: locale) }
        let environments = Self.overrideNames(row.environments)
        help = [template, environments.map { "Environments: \($0)" }, usage.map(LeoUsageFormat.tooltip)].compactMap { $0 }.joined(separator: "\n")
        leadingEmoji = row.appearance?.emoji
        barColor = row.appearance?.color
    }

    /// A compact row's tooltip: the detail line it doesn't draw, the task's
    /// progress (with its percent), then the usual help.
    var compactHelp: String {
        [detail.text, task?.tooltip, help].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The detail line's ink: the state's, except that the "No activity yet"
    /// placeholder stays a step quieter.
    var detailInk: LeoInk {
        if case .progress = detail, isTaskFailure { return .tint(.red) }
        if case .fallback(Self.emptyFallback) = detail, state.detailInk == .secondary { return .tertiary }
        return state.detailInk
    }

    /// Whether the row draws a detail line: the state's, or one the task adds.
    /// A task keeps the line even once its text is gone (it succeeded), so
    /// the row does not change height.
    var hasSecondLine: Bool { state.hasSecondLine || task != nil || showsIdleBrief }

    /// The working symbol turns whenever the agent works, whatever its task:
    /// the left column means the same on every row (B-381).
    var symbolRotates: Bool { state.rotates }

    /// The row's trailing task indicator: the summary's, except that an
    /// indeterminate running task draws nothing (the row's own trailing
    /// content stays). Every indicator left is still: a static pie, the muted
    /// stalled pie, or the failed glyph.
    var taskIndicator: LeoTaskIndicator? {
        switch task?.indicator {
        case .progress(fraction: nil), nil: nil
        case let indicator?: indicator
        }
    }

    /// Whether the leading state symbol (the spinning icon) opens the Tasks
    /// popover: whenever the agent has a task. It is the click route for an
    /// indeterminate task, which draws no trailing indicator. Line 2 never
    /// does: a click there selects the row (B-390 / D-766).
    var symbolOpensTasks: Bool { task != nil }

    /// A stopped agent's name reads secondary.
    var isNameDimmed: Bool { state.isNameDimmed }

    /// "alpha, Needs Permission, Bash": the name's label, which carries the
    /// state the (hidden) symbol draws.
    func accessibilityLabel(name: String) -> String {
        ["\(name), \(state.accessibilityLabel)", barColor?.displayName].compactMap { $0 }.joined(separator: ", ")
    }

    private static func detail(row: LeoAgentRow, error: String?, moveStage: String?, template: String?, usage: LeoAgentUsage?, progress: String?) -> Detail {
        let metadata = row.metadata
        let reason = row.attention == .needsInput ? row.attentionReason : nil
        let attention = reason.flatMap { [$0.tool, $0.detail].compactMap { $0 }.nonEmptyJoined(": ") }
        if let attention { return .attention(attention) }
        if let error, !error.isEmpty { return .error(error) }
        if let moveStage { return .progress("\(moveStage)\u{2026}") }
        if let warning = row.environments?.error, !warning.isEmpty { return .warning(warning) }
        if let progress { return .progress(progress) }
        // A leftover `current_action` on an agent that isn't working is stale.
        let isWorking = metadata?.isWorking == true || row.attention == .working
        if isWorking, let task = metadata?.task { return .task(task) }
        if isWorking, let tool = metadata?.tool { return .tool(tool) }
        if let status = LeoAgentBriefPresentation(brief: row.brief, lastActivity: nil, now: .distantPast)?.status { return .brief(LeoSFTPServerText.isolated(status)) }
        if let turn = row.lastTurn { return .turnPreview(turnLine(turn)) }
        let environments = overrideNames(row.environments).map { "env: \($0)" }
        let fallback = [template, environments, usage.flatMap(LeoUsageFormat.sessionCost)].compactMap { $0 }.nonEmptyJoined(" · ")
        return .fallback(fallback ?? emptyFallback)
    }

    /// The row's task summary. An agent that needs the user shows its
    /// attention instead. Without a clock the newest task update stands in
    /// for "now", so the text is still deterministic.
    private static func taskSummary(row: LeoAgentRow, agentIsInError: Bool, now: Date?) -> LeoTaskRowSummary? {
        guard row.attention != .needsInput, let primary = row.tasks.primary else { return nil }
        return LeoTaskRowPresentation.summary(
            row.tasks.tasks, etaAt: row.tasks.etaAt, agentIsInError: agentIsInError, now: now ?? primary.updatedAt)
    }

    /// "aws, prod": an override's names, in order; nil for the default.
    private static func overrideNames(_ environments: LeoAgentEnvironments?) -> String? {
        guard let environments, environments.isOverride else { return nil }
        return environments.names.nonEmptyJoined(", ")
    }

    private static func turnLine(_ turn: LeoTurnPreview) -> String {
        let text = LeoSFTPServerText.isolated(turn.text)
        return turn.outcome == .aborted ? "Interrupted: \(text)" : text
    }

    /// A working agent is active now, whatever its last reported time.
    private static func lastActive(_ metadata: LeoAgentMetadata?, now: Date?) -> (date: Date, now: Date)? {
        guard let metadata, let now else { return nil }
        if metadata.isWorking { return (now, now) }
        return metadata.lastActiveAt.map { ($0, now) }
    }
}

private extension Array where Element == String {
    /// The parts joined, or nil when there are none.
    func nonEmptyJoined(_ separator: String) -> String? {
        isEmpty ? nil : joined(separator: separator)
    }
}
