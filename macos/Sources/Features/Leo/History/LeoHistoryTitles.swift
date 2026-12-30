import LeoKit

/// What Back and Forward call an entry.
extension LeoSidebarModel {
    /// Nil while `item` can't be shown: its machine is offline, its row is
    /// gone, its dispatch can't be opened, or this window lists no such
    /// terminal.
    func historyTitle(of item: LeoSidebarItemID, terminals: LeoWindowTerminals?) -> String? {
        switch item {
        case .agent(let id):
            guard isReachable(id.host) else { return nil }
            return rows.first { $0.id == id }?.displayName
        case .dispatch(let ref):
            guard isReachable(ref.host), let dispatch = dispatchTarget(ref)?.node.dispatch else { return nil }
            return dispatch.name ?? dispatch.role
        case .terminal(let id):
            return terminals?.rows.first { $0.id == id }?.displayTitle
        case .inbox:
            return "Inbox"
        }
    }

    private func isReachable(_ host: LeoHostID) -> Bool {
        snapshot(for: host)?.connectivity.isOffline == false
    }
}
