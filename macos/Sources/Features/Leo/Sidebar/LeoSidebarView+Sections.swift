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
/// Rename / Density / Delete, and a drop of an agent or another section's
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
        Menu("Density") {
            ForEach(LeoSectionDensity.allCases, id: \.self) { density in
                Toggle(density == .rows ? "Rows" : "Tiles", isOn: Binding(
                    get: { user.density == density },
                    set: { _ in model.performSectionOperation(.setDensity(id: user.id, density), host: host) }
                ))
            }
        }
        Divider()
        Button("Delete…", role: .destructive) { model.requestDeleteSection(user.id, host: host) }
    }

    private func accepts(_ target: LeoSectionDrop.Target) -> (LeoSectionDrop.Dragged) -> Bool {
        { [model] dragged in LeoSectionDrop.operation(dragged: dragged, target: target, layout: model.layouts[host]) != nil }
    }

    private func perform(_ target: LeoSectionDrop.Target) -> (LeoSectionDrop.Dragged) -> Void {
        { [model] dragged in
            guard let op = LeoSectionDrop.operation(dragged: dragged, target: target, layout: model.layouts[host]) else { return }
            model.performSectionOperation(op, host: host)
        }
    }
}

/// An agent row or tile as a drag source (whenever its host has sections) and,
/// inside a user section, a drop target that takes the agent's slot.
struct LeoSectionMemberModifier: ViewModifier {
    let model: LeoSidebarModel
    let section: LeoSidebarSection
    let row: LeoAgentRow
    let index: Int

    @ViewBuilder func body(content: Content) -> some View {
        if model.layouts[row.host] != nil, !LeoSidebarLayout.isFiltering(model.query) {
            if let user = section.user {
                let target = LeoSectionDrop.Target.member(host: row.host, sectionID: user.id, index: memberIndex(in: user))
                content
                    .leoItemDragSource(.agent(row.id), type: .leoSidebarAgent, drags: model.itemDrags)
                    .leoItemDropTarget(
                        types: [.leoSidebarAgent], drags: model.itemDrags,
                        accepts: { [model] in LeoSectionDrop.operation(dragged: $0, target: target, layout: model.layouts[row.host]) != nil },
                        perform: { [model] in
                            guard let op = LeoSectionDrop.operation(dragged: $0, target: target, layout: model.layouts[row.host]) else { return }
                            model.performSectionOperation(op, host: row.host)
                        }
                    )
            } else {
                content.leoItemDragSource(.agent(row.id), type: .leoSidebarAgent, drags: model.itemDrags)
            }
        } else {
            content
        }
    }

    /// The row's offset among the section's stored members, which hidden
    /// (needs-you, deleted) agents can make differ from its place on screen.
    private func memberIndex(in user: LeoAgentSection) -> Int {
        user.agents.firstIndex(of: row.name) ?? index
    }
}
