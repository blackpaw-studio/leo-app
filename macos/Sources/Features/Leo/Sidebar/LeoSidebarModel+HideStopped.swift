import LeoKit

/// Hide Stopped's session state: which sections' stopped agents are revealed.
/// The flag itself is the daemon's (`LeoSectionOperation.setHideStopped`).
extension LeoSidebarModel {
    /// What the layout keeps shown right now.
    var stoppedVisibility: LeoStoppedVisibility {
        LeoStoppedVisibility(selected: selection, unread: unreadAgents, revealed: revealedStopped)
    }

    /// The "N stopped" row's click: reveal the section's stopped agents, or hide them again.
    func toggleStoppedRevealed(_ key: LeoSectionKey) {
        if !revealedStopped.insert(key).inserted { revealedStopped.remove(key) }
    }

    /// The menu's toggle. A section that starts hiding starts closed, however it was left.
    func setHideStopped(_ hide: Bool, sectionID: String, host: LeoHostID) async {
        revealedStopped.remove(LeoSectionKey(host: host, sectionID: LeoSidebarLayout.userSectionID(sectionID)))
        await applySectionOperation(.setHideStopped(id: sectionID, hide), host: host)
    }

    /// Selecting an agent outside a revealed section ends its reveal. No
    /// selection (or a terminal's) leaves them as they are.
    func pruneRevealedStopped() {
        guard let selection, !revealedStopped.isEmpty else { return }
        let home = layouts[selection.host]?.section(containing: selection.name).map {
            LeoSectionKey(host: selection.host, sectionID: LeoSidebarLayout.userSectionID($0.id))
        }
        let kept = revealedStopped.filter { $0 == home }
        if kept != revealedStopped { revealedStopped = kept }
    }
}
