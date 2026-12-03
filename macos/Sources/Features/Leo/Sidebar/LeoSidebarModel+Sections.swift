import Foundation
import LeoKit
import OSLog

/// The daemon's sidebar sections (`sidebar_layout`) in the model: layouts per
/// host (absent = the daemon has none, so local Pinned stays), edits through
/// `LeoSectionLayoutWriter`, the one-time move of local pins into a section,
/// and the assistants suggestion. Every received layout goes through
/// `LeoSectionLayout.adopting`, so a late event or a write's response never
/// regresses a newer state.
extension LeoSidebarModel {
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "LeoSidebarSections")
    static let assistantsSectionName = LeoSectionMigration.assistantsSectionName

    /// A section name the daemon accepts once trimmed.
    static func isValidSectionName(_ name: String) -> Bool {
        LeoSectionLimits.nameLength.contains(name.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count)
    }

    /// The agents drawn in a grid now (an open tiles, chips or focus section),
    /// which have no list row of their own.
    var gridAgentIDs: Set<LeoAgentRow.ID> {
        Set(machineSections.flatMap(\.sections).filter { $0.isGrid && !$0.isCollapsed }.flatMap(\.rows).map(\.id))
    }

    func sectionLayout(for host: LeoHostID) -> LeoSectionLayout? { layouts[host] }

    /// A layout from `host`'s feed (a fetch or an event); nil means its daemon has none.
    func receiveSectionLayout(_ layout: LeoSectionLayout?, for host: LeoHostID) {
        guard isShown(host) else { return }
        guard let layout else {
            layouts[host] = nil
            return
        }
        adoptSectionLayout(layout, for: host)
        guard !preferences.sectionsMigratedHosts.contains(host) else { return }
        let server = layouts[host] ?? layout
        Task { await migrateLocalPins(for: host, server: server) }
    }

    func adoptSectionLayout(_ incoming: LeoSectionLayout, for host: LeoHostID) {
        let adopted = layouts[host].map { $0.adopting(incoming) } ?? incoming
        guard adopted != layouts[host] else { return }
        layouts[host] = adopted
    }

    // MARK: Writing

    /// Applies one edit: shown at once, then written; on a failure the
    /// server's layout (or, with none, the one before the edit) is back and
    /// the sidebar's error line says why.
    func applySectionOperation(_ op: LeoSectionOperation, host: LeoHostID) async {
        guard let current = layouts[host], let client = sectionClients(host) else {
            setPanelError("\(host.displayName) can't store sections.")
            return
        }
        let proposed: LeoSectionLayout
        do {
            proposed = try current.applying(op)
        } catch {
            setPanelError(error.localizedDescription)
            return
        }
        layouts[host] = proposed
        do {
            adoptSectionLayout(try await sectionWriter.apply(op, to: current, via: client), for: host)
        } catch {
            if layouts[host] == proposed { layouts[host] = current }
            switch error as? LeoSectionLayoutError {
            case .retryFailed(let server?): adoptSectionLayout(server, for: host)
            case .reapplyFailed(_, let server): adoptSectionLayout(server, for: host)
            default: break
            }
            Self.logger.error("section write failed: \(error.localizedDescription, privacy: .public)")
            setPanelError(error.localizedDescription)
        }
    }

    /// For the UI: runs `applySectionOperation` without waiting.
    func performSectionOperation(_ op: LeoSectionOperation, host: LeoHostID) {
        Task { await applySectionOperation(op, host: host) }
    }

    /// Deleting a section that holds agents asks first; they return to the automatic groups.
    func deletionNeedsConfirmation(of sectionID: String, host: LeoHostID) -> Bool {
        layouts[host]?.sections.first { $0.id == sectionID }?.agents.isEmpty == false
    }

    // MARK: Migration

    /// The first successful fetch per host moves that host's local pins into a
    /// "Pinned" section (when the daemon has no layout yet) or just drops them
    /// (when it has one): once per host. A refused PUT (409/400) means the
    /// daemon's layout wins; any other failure keeps the pins to try again.
    func migrateLocalPins(for host: LeoHostID, server: LeoSectionLayout) async {
        guard !preferences.sectionsMigratedHosts.contains(host), migratingHosts.insert(host).inserted else { return }
        defer { migratingHosts.remove(host) }
        switch LeoSectionMigration.plan(server: server, localPins: preferences.pinnedNames(on: host)) {
        case .nothing, .clearLocalOnly:
            update(preferences.migratingSections(of: host))
        case .put(let proposed):
            guard let client = sectionClients(host) else { return }
            do {
                adoptSectionLayout(try await client.putLayout(baseRev: proposed.rev, sections: proposed.sections), for: host)
                update(preferences.migratingSections(of: host))
            } catch where Self.isRefusedLayoutWrite(error) {
                update(preferences.migratingSections(of: host))
            } catch {
                Self.logger.error("pin migration failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static func isRefusedLayoutWrite(_ error: any Error) -> Bool {
        if case LeoSectionLayoutError.conflict = error { return true }
        if case LeoDaemonError.daemon(let code, _, _) = error { return code == "invalid_layout" || code == "http_400" }
        return false
    }

    // MARK: Assistants suggestion

    /// The repo-less agents `host` could group as tiles, or nil: its daemon has
    /// no layout, there are fewer than three, or the user said not now.
    func assistantSuggestion(for host: LeoHostID) -> [String]? {
        guard let layout = layouts[host], !preferences.dismissedAssistantSuggestionHosts.contains(host) else { return nil }
        let agents = (snapshots[host]?.rows ?? []).filter { $0.movedTo == nil }.map {
            LeoAgent(
                name: $0.name, template: nil, repo: $0.repo, workspace: nil, branch: nil, canonicalPath: nil,
                status: $0.status, startedAt: nil, restarts: nil, stoppedReason: nil, wakeOnMessage: nil
            )
        }
        return LeoSectionMigration.assistantSuggestion(agents: agents, layout: layout)
    }

    func dismissAssistantSuggestion(for host: LeoHostID) {
        update(preferences.dismissingAssistantSuggestion(on: host))
    }

    func createAssistantsSection(for host: LeoHostID) async {
        guard let names = assistantSuggestion(for: host) else { return }
        await applySectionOperation(
            .create(id: UUID().uuidString, name: Self.assistantsSectionName, density: .tiles, agents: names, index: nil), host: host
        )
    }
}
