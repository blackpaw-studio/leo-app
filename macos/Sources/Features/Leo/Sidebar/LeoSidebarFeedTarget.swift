import Foundation
import LeoKit

enum LeoSidebarConnectionPhase: Sendable {
    case connecting
    case connected(daemon: any LeoDaemonClient, activitySource: LeoSidebarActivitySource)
    case failed(message: String)

    /// Within one generation a connection goes connecting → connected →
    /// failed, never back: `.failed` is terminal.
    var order: Int {
        switch self {
        case .connecting: 1
        case .connected: 2
        case .failed: 3
        }
    }
}

extension LeoSidebarFeed {
    /// Applies a connection-state update for `(host, generation)` from the
    /// machine's connection in `LeoMachineRegistry`. A `(host, generation)` different from the one
    /// currently tracked is a *switch*: every in-flight SSE/list/state task
    /// for the old connection is cancelled and the snapshot resets before
    /// the new phase is applied, so a stale emission from the old connection
    /// can never reach the new target. The same `(host, generation)`
    /// arriving again (e.g. `.connecting` -> `.connected`) is a phase
    /// *update*, not a switch: rows already fetched for it are kept --
    /// `.failed` just greys them via `.failed` connectivity rather than
    /// clearing them, or, once the host has been live, disconnects.
    ///
    /// A new generation of the *same* host while disconnected is the
    /// user's Retry (D-061): the rows stay dimmed under the banner, and
    /// attention keeps its disconnect-recovery state (acknowledgements and
    /// dedupe survive, as a reconnect's baseline expects), until the new
    /// connection's list lands -- or fails, keeping the banner.
    ///
    /// Generations only move forward: `LeoRuntime` forwards each phase in
    /// its own task, so an older generation's phase (or a `.connecting`
    /// for a connection already past it) can arrive late. It's dropped --
    /// it must never reset or disconnect a newer, live connection.
    func updateConnection(host: LeoHostID, generation: Int, phase: LeoSidebarConnectionPhase) {
        guard !isStale(host: host, generation: generation, phase: phase) else {
            Self.logger.log("updateConnection: dropping stale phase host=\(host.displayName, privacy: .public) generation=\(generation) current=\(self.connectionGeneration)")
            return
        }
        let isNewConnection = connectionHost != host || connectionGeneration != generation
        defer { connectionPhaseOrder = phase.order }
        let isRetry = isNewConnection && connectionHost == host && isDisconnected
        if isNewConnection {
            connectionHost = host
            connectionGeneration = generation
            selectedHost = host
            chatGate = LeoChatResyncGate()
            cancelBaselineRetry()
            eventTask?.cancel()
            refreshTask?.cancel()
            activityTask?.cancel()
            cancelLivenessCheck()
            sseRefreshTask?.cancel()
            sseRefreshTask = nil
            activityCoalesceTask?.cancel()
            activityCoalesceTask = nil
            activityCoalescer = LeoActivityCoalescer()
            _ = scheduler.reduce(.refreshCancelled)
            // The old connection's SSE-connectivity state is meaningless for
            // the new one -- without this, a switch away from a connected
            // SSE stream would leave `shouldPoll` stuck `false` until the
            // new connection's own SSE reported in, killing the 30s fallback
            // poll in the meantime (see LeoSidebarFeedHostSwitchTests).
            scheduler.resetConnectionTracking()
            activityByName = [:]
            resetMetadata()
            bufferedActivity = LeoActivityCoalescer()
            attentionTask?.cancel()
            attentionTask = nil
            needsState = true
            recovering = false
            awaitingHello = false
            if case .disconnected(let reason, _) = snapshot.connectivity, isRetry {
                scheduleAttentionTick()
                snapshot = .init(rows: snapshot.rows, connectivity: .disconnected(reason: reason, isRetrying: true), generation: snapshot.generation + 1)
            } else {
                attention.switchHost(host)
                resetDispatches()
                resetTurns()
                resetSectionLayout()
                resetCompactions()
                resetTasks()
                wasLive = false
                snapshot = .init(rows: [], connectivity: .loading, generation: snapshot.generation + 1)
            }
        }

        switch phase {
        case .connecting:
            selectedHostAvailable = false
            // Pause the scheduler explicitly (not just guard on
            // `selectedHostAvailable` in `tick()`/`refresh()`): a poll tick
            // that lands while connecting would otherwise return without
            // rescheduling `pollTask`, permanently killing periodic polling
            // even after a later `.connected` -- since nothing would ever
            // call `.scheduleTick` again. `.connected` below explicitly
            // resumes (and reschedules) via the same `sidebarVisibleCountChanged`
            // transition.
            process(scheduler.reduce(.sidebarVisibleCountChanged(0)))
            pollTask?.cancel()
            if isNewConnection { emit() }
        case .connected(let daemon, let activitySource):
            self.daemon = daemon
            self.activitySource = activitySource
            selectedHostAvailable = true
            startEventTask()
            // `sidebarVisibleCountChanged` only produces an output on an
            // actual visibility *transition* -- which is exactly what's
            // needed the very first time a connection is established
            // (`setInitialPolling` deliberately didn't trigger one, so the
            // scheduler is still at `visibleCount == 0` here) to kick off
            // periodic ticking. A later switch while already polling is NOT
            // a transition (the scheduler is already at the target count),
            // so it produces no output -- fall back to a direct one-shot
            // `refresh()` for that connection instead. Either way this is
            // exactly one refresh, never both.
            let outputs = scheduler.reduce(.sidebarVisibleCountChanged(pollingRequested ? 1 : 0))
            if outputs.isEmpty {
                refresh()
            } else {
                process(outputs)
            }
        case .failed(let message) where wasLive || isDisconnected:
            // A live tunnel died, or a Retry's connect failed: keep the rows
            // under the banner with this reason.
            disconnect(reason: message)
        case .failed(let message):
            selectedHostAvailable = false
            snapshot = .init(rows: snapshot.rows, connectivity: .failed(message: message), generation: snapshot.generation + 1)
            refreshTask?.cancel()
            activityTask?.cancel()
            // A cancelled state fetch never delivered its baseline.
            needsState = true
            _ = scheduler.reduce(.refreshCancelled)
            process(scheduler.reduce(.sidebarVisibleCountChanged(0)))
            pollTask?.cancel()
            emit()
        }
    }

    /// An older generation, or a phase for the current connection that
    /// doesn't move it forward (a late `.connecting`, or a `.connected`
    /// queued behind the tunnel's `.failed` for the same generation).
    private func isStale(host: LeoHostID, generation: Int, phase: LeoSidebarConnectionPhase) -> Bool {
        if generation < connectionGeneration { return true }
        guard host == connectionHost, generation == connectionGeneration else { return false }
        return phase.order <= connectionPhaseOrder
    }
}
