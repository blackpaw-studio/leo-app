import Foundation
import LeoKit
import OSLog

/// The `.turn` scope: the agent's recorded turns, and one turn's diff read by git at the turn's root.
extension LeoChangesModel {
    static let prunedTurnMessage = "This turn is no longer available"
    private static var turnLogger: Logger { LeoLog.logger() }

    /// The turn the review shows, if it shows one.
    var shownTurn: LeoTurnRange? {
        if case .turn(let range) = scope { range } else { nil }
    }

    /// The folder the shown paths are relative to: the turn's own in a turn, never the Files root.
    var pathRoot: String? { shownTurn == nil ? root : turnRoot }

    /// The git the shown scope reads: a turn's own, else the row's.
    func activeSource() -> (any LeoChangesSource)? {
        guard shownTurn != nil else { return dependencies.source() }
        return dependencies.turnSource(turnList?.root)
    }

    /// Whether the listed file has uncommitted edits. The badges are the Files root's: in a turn of
    /// another worktree they say nothing about the turn's file.
    func hasUncommittedEdits(_ path: String) -> Bool {
        (shownTurn == nil || turnRoot == root) && gitBadges[path] != nil
    }

    /// Reads the turn list. An answer newer than the published one wins; a failed request keeps the
    /// last list, leaves older ones still on the way to answer, and says nothing about the review.
    func refreshTurns() async {
        guard !isStopped else { return }
        turnListGeneration += 1
        let current = turnListGeneration
        guard let turns = dependencies.turns() else { return publishTurns(nil, request: current) }
        let list: LeoTurnList
        do {
            list = try await turns.list()
        } catch LeoTurnError.unsupported(let reason) {
            list = LeoTurnList(supported: false, reason: reason)
        } catch {
            Self.turnLogger.log("turn list failed: \(String(describing: error), privacy: .public)")
            return
        }
        publishTurns(list, request: current)
    }

    /// An Undo or Redo ran: the turn list (what can be undone now) and the Files badges are read
    /// again. The turn's own diff is between two snapshots and stays.
    func turnFilesMayHaveChanged() async {
        await refreshTurns()
        await refresh(.agentIdle)
    }

    private func publishTurns(_ list: LeoTurnList?, request: Int) {
        guard request > turnListPublished, !isStopped else { return }
        turnListPublished = request
        guard list != turnList else { return }
        let moved = if let old = turnList?.root, let new = list?.root { old != new } else { false }
        turnList = list
        if moved, shownTurn != nil { reloadTurn() }
    }

    /// A turn's two snapshots never change, so its diff is read once (again only for ⌘R, "Show All"
    /// or a batch that failed). Every refresh then brings the Files badges up to date.
    func performTurn(_ reason: RefreshReason, generation current: Int) async {
        // The list names the root: without one (the workspace just moved), ask before reading anything.
        if turnList == nil {
            await refreshTurns()
            guard current == generation else { return }
        }
        guard !isStopped, let source = activeSource() else { return sourceIsMissing() }
        if changeSet == nil || !unloaded.isEmpty || reason == .manual || reason == .showAll {
            await loadTurn(reason, source: source, generation: current)
        } else {
            isLoading = false  // a load this refresh overtook had already landed
            setStale(false)
        }
        guard current == generation else { return }
        await probeBadges(generation: current)
    }

    private func loadTurn(_ reason: RefreshReason, source: any LeoChangesSource, generation current: Int) async {
        if changeSet == nil { phase = .loading }
        isLoading = true
        defer { if current == generation { isLoading = false } }
        do {
            guard let found = try await source.repositoryRoot() else {
                if current == generation { phase = .notRepository }
                return
            }
            guard current == generation else { return }
            turnRoot = found
            let list = try await source.changeList(scope, hideWhitespace: hideWhitespace)
            guard current == generation else { return }
            _ = try await load(list, reason: reason, headMoved: false, bytesMoved: [], source: source, generation: current)
        } catch {
            await turnLoadFailed(error, generation: current)
        }
    }

    /// The daemon keeps the last few turns: one that left the list can't be read any more. A diff
    /// already on screen stays.
    private func turnLoadFailed(_ error: Error, generation current: Int) async {
        guard current == generation, let range = shownTurn else { return }
        await refreshTurns()
        guard current == generation else { return }
        if let turnList, turnList.supported, turnList.turn(seq: range.seq) == nil {
            if changeSet == nil { phase = .unavailable(Self.prunedTurnMessage) }
            return
        }
        handle(error, generation: current)
    }

    /// The Files browser's badges, from the row's own git: best-effort, since its folder may not be
    /// a repository at all and the turn doesn't depend on it.
    private func probeBadges(generation current: Int) async {
        guard let source = dependencies.source() else { return }
        do {
            if root == nil {
                guard let found = try await source.repositoryRoot() else { return }
                let prefix = try await source.workspacePrefix()
                guard current == generation else { return }
                rootPrefix = prefix
                root = found
            }
            let probe = try await source.probe(skipping: [])
            guard current == generation else { return }
            if gitBadges != probe.badges { gitBadges = probe.badges }
        } catch {
            Self.turnLogger.debug("badge probe failed: \(String(describing: error), privacy: .public)")
        }
    }
}
