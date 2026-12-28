import AppKit
import SwiftUI
import LeoKit

/// Spotlight-style body for `LeoAgentPalettePanel`: a search field over a
/// keyboard/mouse-navigable row list built from `LeoAgentPaletteModel.rows`.
/// The search field is `LeoAgentPaletteSearchField` (a bridged `NSTextField`),
/// not a plain SwiftUI `TextField` -- see its doc for why ↑/↓/Return/Esc
/// need to be intercepted at the field-editor level.
struct LeoAgentPaletteView: View {
    @ObservedObject var model: LeoAgentPaletteModel
    let onCommit: (LeoPickerChoice) -> Void
    let onRetry: (LeoHostID) -> Void

    var body: some View {
        VStack(spacing: 0) {
            searchField
            Divider()
            rowList
            if let error = model.attachError {
                Divider()
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
        }
        .frame(width: 640)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.title3)
            LeoAgentPaletteSearchField(
                text: $model.filterText,
                onMoveUp: { model.moveSelection(by: -1) },
                onMoveDown: { model.moveSelection(by: 1) },
                onSubmit: { commitSelection(placement: $0) },
                onCancel: { onCommit(.cancel) }
            )
            // D-104: Return shows the agent in this window; say how to
            // get a new one. In the header, so the panel's height is unchanged.
            if model.offersNewWindow {
                Text("⌘↩ New Window")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .help("Return shows the agent in this window. ⌘Return opens it in a new window.")
                    .accessibilityLabel("Command-Return opens the agent in a new window")
            }
        }
        .padding(16)
    }

    private var rowList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.offset) { index, row in
                        LeoAgentPaletteRowView(
                            row: row,
                            isSelected: index == model.selectedIndex,
                            nameHighlights: { model.nameHighlights(for: $0) },
                            onRetry: onRetry
                        )
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                model.select(index)
                                commitSelection(placement: LeoAttachPlacement(modifierFlags: NSEvent.modifierFlags))
                            }
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 360)
            .onChange(of: model.selectedIndex) { newValue in
                guard let newValue else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func commitSelection(placement: LeoAttachPlacement) {
        guard let choice = model.confirm(placement: placement) else { return }
        onCommit(choice)
    }
}

private struct LeoAgentPaletteRowView: View {
    let row: LeoAgentPaletteModel.Row
    let isSelected: Bool
    /// Name characters the filter matched, drawn bold (B-042).
    let nameHighlights: (LeoAgentRow) -> [Int]
    let onRetry: (LeoHostID) -> Void

    var body: some View {
        HStack(spacing: 10) {
            content
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? Color(nsColor: .selectedContentBackgroundColor) : .clear,
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
    }

    @ViewBuilder private var content: some View {
        switch row {
        case .agent(let agentRow):
            agentContent(agentRow)
        case .newAgent:
            Image(systemName: "plus.circle").foregroundStyle(.secondary)
            Text("New Agent…")
        case .plainShell:
            Image(systemName: "terminal").foregroundStyle(.secondary)
            Text("Plain Shell")
        case .status(let host, let text, let hint, let canRetry):
            statusContent(text: text, hint: hint, canRetry: canRetry) { onRetry(host) }
        case .disconnected(let host, let banner):
            disconnectedContent(banner) { onRetry(host) }
        }
    }

    @ViewBuilder private func agentContent(_ agentRow: LeoAgentRow) -> some View {
        activityDot(agentRow)
        VStack(alignment: .leading, spacing: 2) {
            nameText(agentRow).font(.body)
            if let repo = agentRow.repo, !repo.isEmpty {
                Text(repo).font(.caption).foregroundStyle(.secondary)
            }
        }
        Spacer(minLength: 8)
        if case .remote(let name) = agentRow.host {
            Text(name)
                .font(.caption2)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.secondary.opacity(0.15), in: Capsule())
                .foregroundStyle(.secondary)
        }
    }

    /// Same bolding as the sidebar row (B-009).
    private func nameText(_ agentRow: LeoAgentRow) -> Text {
        LeoFuzzyMatcher.highlightRuns(name: agentRow.displayName, offsets: nameHighlights(agentRow)).reduce(Text("")) { text, run in
            text + Text(run.text).fontWeight(run.isMatched ? .bold : nil)
        }
    }

    @ViewBuilder private func activityDot(_ agentRow: LeoAgentRow) -> some View {
        switch agentRow.activity {
        case .unknown:
            // No activity data yet -- not an error, so show nothing.
            Color.clear.frame(width: 7, height: 7).accessibilityHidden(true)
        default:
            let presentation = LeoStatusPresentation.activity(agentRow.activity)
            Image(systemName: presentation.symbolName)
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(presentation.color)
                .frame(width: 7, height: 7)
                .accessibilityLabel(presentation.accessibilityLabel)
        }
    }

    /// Same treatment as the sidebar banner (B-038): the reason is one
    /// tail-truncated line with the full text as tooltip and AX label.
    @ViewBuilder private func disconnectedContent(_ banner: LeoDisconnectedBanner, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(banner.title).font(.body).foregroundStyle(.secondary)
            Text(banner.reason)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(banner.reasonLineLimit)
                .truncationMode(.tail)
                .help(banner.reasonHelp)
                .accessibilityLabel(banner.reasonHelp)
        }
        Spacer(minLength: 8)
        Button("Retry", action: retry)
            .buttonStyle(.borderless)
    }

    @ViewBuilder private func statusContent(text: String, hint: String?, canRetry: Bool, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).font(.body).foregroundStyle(.secondary)
            if let hint, !hint.isEmpty {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        }
        Spacer(minLength: 8)
        if canRetry {
            Button("Retry", action: retry)
                .buttonStyle(.borderless)
        }
    }
}
