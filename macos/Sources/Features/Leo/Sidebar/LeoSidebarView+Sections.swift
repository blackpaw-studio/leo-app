import SwiftUI
import LeoKit

/// The pieces of the sidebar that belong to the daemon's sections: the
/// assistants suggestion row, a user section's header menu and drag and drop,
/// and the drag and drop on each agent.
extension LeoSidebarView {
    /// The inline "Group N assistants as tiles?" row: while the filter is
    /// empty and the host's daemon has sections.
    func showsAssistantSuggestion(_ host: LeoHostID) -> Bool {
        !LeoSidebarLayout.isFiltering(model.query) && model.assistantSuggestion(for: host) != nil
    }

    func assistantSuggestionRow(count: Int, host: LeoHostID) -> some View {
        LeoAssistantSuggestionRow(
            count: count,
            create: { Task { await model.createAssistantsSection(for: host) } },
            dismiss: { model.dismissAssistantSuggestion(for: host) }
        )
        .listRowInsets(LeoDispatchRowMetrics.agentRowInsets)
    }
}

/// "Group 4 assistants as tiles?" with [Create] and [Not now].
struct LeoAssistantSuggestionRow: View {
    let count: Int
    let create: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Group \(count) assistants as tiles?")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Create", action: create)
                Button("Not now", action: dismiss)
            }
            .controlSize(.small)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }
}

/// A subsection header's section menu and drop targets: a user section's
/// Rename / Style / Sort By / Hide Stopped / Delete, and a drop of an agent or another section's
/// header; an automatic group takes an agent out of its section.
struct LeoSectionHeaderModifier: ViewModifier {
    let model: LeoSidebarModel
    let section: LeoSidebarSection
    let host: LeoHostID

    @ViewBuilder func body(content: Content) -> some View {
        if let user = section.user, !LeoSidebarLayout.isFiltering(model.query) {
            content
                .contextMenu { menu(for: user) }
                .leoItemDropTarget(types: [.leoSidebarAgent, .leoSidebarUserSection], drags: model.itemDrags, accepts: accepts(.sectionHeader(host: host, sectionID: user.id)), perform: perform(.sectionHeader(host: host, sectionID: user.id)))
        } else if model.layouts[host] != nil, section.id != LeoSidebarLayout.needsYouSectionID, !LeoSidebarLayout.isFiltering(model.query) {
            content
                .leoItemDropTarget(types: [.leoSidebarAgent], drags: model.itemDrags, accepts: accepts(.automaticGroup(host: host)), perform: perform(.automaticGroup(host: host)))
        } else {
            content
        }
    }

    @ViewBuilder private func menu(for user: LeoAgentSection) -> some View {
        Button("Rename…") { model.promptRenameSection(user.id, host: host) }
        Menu("Style") {
            ForEach(LeoSectionStylePresentation.menuItems(current: user.style, supportsStyle: user.supportsStyle), id: \.style) { item in
                Toggle(item.title, isOn: Binding(
                    get: { item.isChecked },
                    set: { _ in
                        guard let op = LeoSectionStylePresentation.operation(choosing: item, in: user.id) else { return }
                        model.performSectionOperation(op, host: host)
                    }
                ))
                .disabled(!item.isEnabled)
                .help(item.help ?? "")
            }
        }
        Menu("Sort By") {
            ForEach(LeoSectionSortPresentation.menuItems(current: user.sort), id: \.sort) { item in
                Toggle(item.title, isOn: Binding(
                    get: { item.isChecked },
                    set: { _ in model.performSectionOperation(.setSort(id: user.id, item.sort), host: host) }
                ))
            }
        }
        let hideStopped = LeoSectionHideStoppedPresentation.menuItem(for: user)
        Toggle(hideStopped.title, isOn: Binding(
            get: { hideStopped.isChecked },
            set: { hide in Task { await model.setHideStopped(hide, sectionID: user.id, host: host) } }
        ))
        .disabled(!hideStopped.isEnabled)
        .help(hideStopped.help ?? "")
        Divider()
        Button("Delete…", role: .destructive) { model.requestDeleteSection(user.id, host: host) }
    }

    /// The names in this section as displayed, for a drop inside a sorted one.
    private func shown(_ sectionID: String) -> [String] { section.id == LeoSidebarLayout.userSectionID(sectionID) ? section.displayRows.map(\.name) : [] }

    private func accepts(_ target: LeoSectionDrop.Target) -> (LeoSectionDrop.Dragged) -> Bool {
        { [model] dragged in LeoSectionDrop.operation(dragged: dragged, target: target, layout: model.layouts[host], shown: shown) != nil }
    }

    private func perform(_ target: LeoSectionDrop.Target) -> (LeoSectionDrop.Dragged) -> Void {
        { [model] dragged in
            guard let op = LeoSectionDrop.operation(dragged: dragged, target: target, layout: model.layouts[host], shown: shown) else { return }
            model.performSectionOperation(op, host: host)
        }
    }
}

/// An agent row or tile inside a user section as a drop target that takes the
/// agent's slot. Dragging it starts in AppKit (`LeoSidebarDragHandle`).
struct LeoSectionMemberModifier: ViewModifier {
    let model: LeoSidebarModel
    let section: LeoSidebarSection
    let row: LeoAgentRow
    let index: Int
    /// The Focus card: a drop on it makes the agent the focus agent.
    var isFocusCard = false

    @ViewBuilder func body(content: Content) -> some View {
        if model.layouts[row.host] != nil, !LeoSidebarLayout.isFiltering(model.query) {
            if let user = section.user {
                let target: LeoSectionDrop.Target = isFocusCard
                    ? .focusCard(host: row.host, sectionID: user.id)
                    : .member(host: row.host, sectionID: user.id, index: memberIndex(in: user))
                content
                    .leoItemDropTarget(
                        types: [.leoSidebarAgent], drags: model.itemDrags,
                        accepts: { [model] in LeoSectionDrop.operation(dragged: $0, target: target, layout: model.layouts[row.host], shown: shown) != nil },
                        perform: { [model] in
                            guard let op = LeoSectionDrop.operation(dragged: $0, target: target, layout: model.layouts[row.host], shown: shown) else { return }
                            model.performSectionOperation(op, host: row.host)
                        }
                    )
            } else {
                content
            }
        } else {
            content
        }
    }

    /// The names in this section as displayed.
    private func shown(_ sectionID: String) -> [String] { section.displayRows.map(\.name) }

    /// The row's slot: its offset among the stored members for a manual
    /// section (hidden needs-you or deleted agents can make that differ from
    /// its place on screen), its place on screen for a sorted one.
    private func memberIndex(in user: LeoAgentSection) -> Int {
        user.sort.effective == .manual ? user.agents.firstIndex(of: row.name) ?? index : index
    }
}
