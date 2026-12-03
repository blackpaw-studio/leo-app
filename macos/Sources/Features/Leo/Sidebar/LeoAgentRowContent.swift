import SwiftUI
import LeoKit

/// An agent row: a leading state symbol, then the name line (the emoji, the
/// name and the last-active time, a state word, or a spinner while an action
/// is pending) and, for states that have one, a detail line aligned with the
/// name, then the agent's color bar (or a blank slot of the same width) on
/// the trailing edge. Each line is pinned to a fixed height and whether there is a
/// second line is fixed per state, so the row never resizes as its content
/// changes.
struct LeoAgentRowContent: View {
    let row: LeoAgentRow
    let error: String?
    /// The stage the daemon reports for this row's running move or copy (B-395).
    var moveStage: String?
    let isSelected: Bool
    let isPending: Bool
    /// Name characters the search query matched, drawn bold.
    let nameHighlights: [Int]
    /// Whether the row sits in the Working section (grouped by attention):
    /// one line, with the word trailing.
    var inWorkingSection = false
    /// Unread chat messages from the agent, as a capsule at the end of the
    /// name line. Independent of the leading attention symbol.
    var unreadCount = 0
    /// Compact (a section's style): never a detail line, whatever the state;
    /// the tooltip carries it.
    var isCompact = false
    /// B-331: set only for a row with dispatches.
    var subagents: Subagents?
    /// Dismisses a failed task from the popover on the row's indicator.
    var dismissTask: (LeoAgentTask) -> Void = { _ in }
    /// The task popover on the indicator. Owned by the row, so its VoiceOver
    /// action can open it.
    var showingTasks: Binding<Bool> = .constant(false)

    /// The row's dispatch rows are collapsed or shown: a chevron (outside
    /// the row's click area) and, while collapsed, how many are running.
    struct Subagents {
        let isCollapsed: Bool
        let runningCount: Int
        let toggle: () -> Void

        /// What the toggle does now: the chevron's label and tooltip, and
        /// the row's named VoiceOver action (the chevron is folded into the
        /// row's one accessibility element).
        var actionName: String { Self.actionName(isCollapsed: isCollapsed) }

        static func actionName(isCollapsed: Bool) -> String { isCollapsed ? "Show Subagents" : "Hide Subagents" }
    }

    var body: some View {
        if row.tasks.isEmpty {
            content(now: nil)
        } else {
            // The elapsed and remaining times move on their own.
            TimelineView(LeoTaskTickSchedule(row.tasks)) { context in content(now: context.date) }
        }
    }

    private func content(now: Date?) -> some View {
        let presentation = LeoAgentRowPresentation(row: row, error: error, moveStage: moveStage, now: now, inWorkingSection: inWorkingSection)
        return HStack(alignment: .top, spacing: LeoAgentRowMetrics.symbolSpacing) {
            stateSymbol(presentation)
            VStack(alignment: .leading, spacing: LeoAgentRowMetrics.lineSpacing) {
                nameLine(presentation)
                if presentation.hasSecondLine, !isCompact { detailLine(presentation) }
            }
        }
        // The color bar spans the row's lines without adding to its height.
        .padding(.trailing, LeoAgentRowMetrics.colorBarSlot)
        .background(alignment: .trailing) { colorBar(presentation.barColor) }
        .padding(.vertical, LeoAgentRowMetrics.verticalPadding)
        .help(isCompact ? presentation.compactHelp : presentation.help)
    }

    private func nameLine(_ presentation: LeoAgentRowPresentation) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: LeoAgentRowMetrics.emojiSpacing) {
                if let emoji = presentation.leadingEmoji {
                    // Its own Text, so name highlights still index the name.
                    Text(emoji)
                        .font(.callout)
                        .lineLimit(1)
                        .fixedSize()
                        .accessibilityHidden(true)
                }
                nameText
                    .fontWeight(.medium)
                    .foregroundStyle(presentation.isNameDimmed ? .secondary : .primary)
                    .lineLimit(1)
                    .accessibilityLabel(presentation.accessibilityLabel(name: row.displayName))
            }
            .frame(minWidth: LeoAgentRowMetrics.minimumNameWidth, alignment: .leading)
            Spacer(minLength: 4)
            LeoAgentBrowserBadge(host: row.host, agent: row.name, isSelected: isSelected)
            if row.movedTo == nil { LeoPluginRowAccessories(host: row.host, agent: row.name, isSelected: isSelected) }
            trailing(presentation)
            LeoUnreadCountBadge(count: unreadCount, isOnSelection: isSelected)
            if let subagents { subagentsControls(subagents) }
        }
        .frame(height: LeoAgentRowMetrics.nameLineHeight)
        // Anchored on the name line, not the indicator: the row's VoiceOver
        // action opens it even when no indicator is drawn (a failed task on an
        // errored agent), and it outlives the indicator changing shape.
        .popover(isPresented: showingTasks, arrowEdge: .trailing) {
            LeoTaskPopover(agentName: row.displayName, emoji: row.appearance?.emoji, tasks: row.tasks, dismiss: dismissTask)
        }
    }

    @ViewBuilder private func subagentsControls(_ subagents: Subagents) -> some View {
        if subagents.isCollapsed { LeoRunningSubagentsBadge(count: subagents.runningCount, isOnSelection: isSelected) }
        Button(action: subagents.toggle) {
            Image(systemName: subagents.isCollapsed ? "chevron.right" : "chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(width: LeoAgentRowMetrics.disclosureSize, height: LeoAgentRowMetrics.disclosureSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(subagents.actionName)
        .help(subagents.actionName)
        .leoSelectionDisabled()
    }

    @ViewBuilder private func colorBar(_ color: LeoAppearanceColor?) -> some View {
        if let color {
            RoundedRectangle(cornerRadius: LeoAgentRowMetrics.colorBarWidth / 2)
                .fill(color.swiftUIColor)
                .frame(width: LeoAgentRowMetrics.colorBarWidth)
                .accessibilityHidden(true)
        }
    }

    private var nameText: Text {
        LeoFuzzyMatcher.highlightRuns(name: row.displayName, offsets: nameHighlights).reduce(Text("")) { text, run in
            text + Text(run.text).fontWeight(run.isMatched ? .bold : nil)
        }
    }

    /// A pending action replaces everything. Otherwise a still task indicator
    /// replaces the time (an indeterminate task has none); a state word (Compacting) stays beside it. Only a
    /// row with a "last active" time re-renders it, once a minute -- never per
    /// event.
    @ViewBuilder private func trailing(_ presentation: LeoAgentRowPresentation) -> some View {
        let state = presentation.state
        if isPending {
            ProgressView().controlSize(.small)
        } else {
            if let word = state.trailingWord, let ink = state.trailingInk {
                Text(word)
                    .font(.caption)
                    .foregroundStyle(ink.style(isSelected: isSelected))
                    .lineLimit(1)
                    .fixedSize()
            }
            if let task = presentation.task, let indicator = presentation.taskIndicator {
                taskIndicator(indicator, tooltip: task.tooltip)
            } else if state.trailingWord == nil, row.metadata?.lastActiveAt != nil || row.metadata?.isWorking == true {
                TimelineView(.everyMinute) { context in
                    timeText(LeoAgentRowPresentation(row: row, error: error, moveStage: moveStage, now: context.date, inWorkingSection: inWorkingSection))
                }
            }
        }
    }

    @ViewBuilder private func timeText(_ presentation: LeoAgentRowPresentation) -> some View {
        if let label = presentation.lastActive {
            Text(label)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(presentation.lastActiveSpoken ?? label)
        }
    }

    /// An error is the one detail that wraps (B-351): a refused action's
    /// reason must read at normal sidebar width without hovering. Two lines at
    /// most, then it truncates; the tooltip carries the full text. Every other
    /// detail is one fixed-height line, so a tool starting never moves rows.
    private func detailLine(_ presentation: LeoAgentRowPresentation) -> some View {
        let lines = presentation.detail.maxLines
        return HStack(alignment: .top, spacing: 4) {
            Text(presentation.detail.text)
                .font(.caption)
                .foregroundStyle(presentation.detailInk.style(isSelected: isSelected))
                .lineLimit(lines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: lines > 1)
                .help(presentation.detail.text)
            Spacer(minLength: 0)
        }
        .frame(minHeight: LeoAgentRowMetrics.detailLineHeight, alignment: .topLeading)
        .frame(height: lines > 1 ? nil : LeoAgentRowMetrics.detailLineHeight, alignment: .topLeading)
    }

    /// With a task, the spinning symbol opens the Tasks popover, as the
    /// trailing indicator does (the only click route for an indeterminate
    /// task, which draws no indicator). An AppKit target, for the same reason
    /// as the indicator's. Without one it is plain: a click selects the row.
    @ViewBuilder private func stateSymbol(_ presentation: LeoAgentRowPresentation) -> some View {
        let symbol = LeoAgentStateSymbolView(state: presentation.state, rotates: presentation.symbolRotates, isSelected: isSelected)
        if presentation.symbolOpensTasks, let task = presentation.task {
            symbol
                .overlay(LeoTaskBarClickTarget { showingTasks.wrappedValue = true })
                .help(task.tooltip)
        } else {
            symbol
        }
    }

    /// Clicking the indicator opens every task of the agent, and is not a
    /// row click (the catcher skips clicks that land on the target).
    private func taskIndicator(_ indicator: LeoTaskIndicator, tooltip: String) -> some View {
        LeoTaskIndicatorView(indicator: indicator, isSelected: isSelected)
            .frame(width: LeoAgentRowMetrics.taskIndicatorHitSize, height: LeoAgentRowMetrics.taskIndicatorHitSize)
            // An AppKit target, not a Button: the list would select the row
            // on mouse-down before a SwiftUI button saw the click.
            .overlay(LeoTaskBarClickTarget { showingTasks.wrappedValue = true })
            .help(tooltip)
            // The row's one element speaks the value and offers "Show Tasks".
            .accessibilityHidden(true)
    }
}
