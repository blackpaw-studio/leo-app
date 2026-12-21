import ComposableArchitecture

/// Records breadcrumbs around the app reducer: every action that changes
/// the open chat, the pending chat or the selected tab (before and after),
/// plus scene-phase and daemon load/connect events. Action names are case
/// labels only, so no payload (message text included) reaches the log.
struct NavTracing<Base: Reducer>: Reducer where Base.State == AppFeature.State, Base.Action == AppFeature.Action {
    @Dependency(\.navBreadcrumbs) var breadcrumbs
    let base: Base

    private struct Snapshot: Equatable {
        var tab: AppTab
        var chat: AgentRef?
        var pendingChat: AgentRef?

        init(_ state: AppFeature.State) {
            tab = state.selectedTab
            chat = state.chat?.ref
            pendingChat = state.pendingChat
        }

        /// Text is built here, only once something differs.
        func changes(to after: Snapshot) -> [String] {
            func name(_ ref: AgentRef?) -> String { ref.map { "\($0.daemonID)/\($0.name)" } ?? "nil" }
            return [
                tab == after.tab ? nil : "selectedTab: \(tab) -> \(after.tab)",
                chat == after.chat ? nil : "chat: \(name(chat)) -> \(name(after.chat))",
                pendingChat == after.pendingChat
                    ? nil : "pendingChat: \(name(pendingChat)) -> \(name(after.pendingChat))"
            ].compactMap { $0 }
        }
    }

    func reduce(into state: inout AppFeature.State, action: AppFeature.Action) -> Effect<AppFeature.Action> {
        let before = Snapshot(state)
        let effect = base.reduce(into: &state, action: action)
        switch action {
        case .scenePhaseChanged(let isActive): breadcrumbs.record(.scenePhaseChanged(isActive: isActive))
        case .fleet(.daemonsLoaded(let daemons)): breadcrumbs.record(.daemonsLoaded(ids: daemons.map(\.id)))
        case .fleet(.connected(let id, _, _, _)):
            breadcrumbs.record(.connected(daemonID: id, sessionCount: state.fleet.sessions.count))
        default: break
        }
        let after = Snapshot(state)
        if before != after {
            let changes = before.changes(to: after)
            breadcrumbs.record(.stateChanged(action: Self.label(action), changes: changes))
        }
        return effect
    }

    /// `chat.send` style path of enum case labels, never payloads.
    private static func label(_ value: Any, depth: Int = 0) -> String {
        guard depth < 4, let child = Mirror(reflecting: value).children.first, let name = child.label else {
            return depth == 0 ? "\(value)".prefix { $0 != "(" }.description : ""
        }
        let rest = label(child.value, depth: depth + 1)
        return rest.isEmpty ? name : "\(name).\(rest)"
    }
}
