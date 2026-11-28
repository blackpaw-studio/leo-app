import Foundation
import LeoKit

/// Row metadata (B-011, D-074): last-active time and current task, taken
/// only from whole `/state` snapshots -- never merged from `agent_activity`
/// payloads. An activity or lifecycle event only asks for a fresh snapshot
/// (polls never do): one fetch in flight at a time, fetches starting at
/// least `metadataFetchCooldown` apart (B-469: a noisy fleet never idles),
/// and one trailing refetch for whatever asked meanwhile. Snapshots apply in request order (an older one
/// landing late is dropped), only within the generation that asked, and
/// attach to rows by `started_at` (see `LeoAgentMetadataIndex`).
extension LeoSidebarFeed {
    /// Least time between two `/state` fetch starts for metadata (B-469).
    static let metadataFetchCooldown: TimeInterval = 1
    static var metadataFetchCooldownNanoseconds: UInt64 { UInt64(metadataFetchCooldown * 1_000_000_000) }

    /// What the rows show: metadata, environments, appearance and display names overlaid
    /// (attention goes on top in `emit`).
    var displayedSnapshot: LeoSidebarSnapshot {
        snapshot.overlayingMetadata(metadata)
            .overlayingEnvironments(environments, features: daemonFeatures)
            .overlayingAppearance(appearance, features: daemonFeatures)
            .overlayingBriefs(briefs, features: daemonFeatures)
            .overlayingDisplayNames(displayNames)
            .overlayingHarness(harnesses)
            .overlayingTasks({ [self] in rowTasks(for: $0) }, features: daemonFeatures)
    }

    /// Asks for a fresh snapshot. A no-op while recovering or while a
    /// `/state` baseline is pending: that fetch carries the metadata too.
    /// Asked while one is in flight or cooling down, it waits for the one
    /// trailing fetch.
    func requestMetadataRefresh() {
        guard running, selectedHostAvailable, !isDisconnected, !recovering, !needsState else { return }
        guard metadataInFlight == nil, metadataCooldownTask == nil else {
            metadataRefreshPending = true
            return
        }
        startMetadataFetch()
    }

    /// Reserves the next snapshot request number; results apply only in
    /// increasing order.
    func nextMetadataRequest() -> Int {
        metadataRequestSeq += 1
        return metadataRequestSeq
    }

    /// Applies snapshot `request` of generation `generation` as a whole,
    /// continuing the activity streaks of the one before it (B-063).
    /// Returns whether it was current enough to apply.
    @discardableResult
    func applyMetadata(_ state: [LeoObservedAgent], request: Int, generation: Int, taskMark: Int? = nil) -> Bool {
        guard running, generation == snapshot.generation, request > metadataAppliedSeq else { return false }
        metadataAppliedSeq = request
        metadata = LeoAgentMetadataIndex(state: state, previous: metadata)
        environments = LeoAgentEnvironmentsIndex(state: state)
        appearance = LeoAgentAppearanceIndex(state: state)
        briefs = LeoAgentBriefIndex(state: state)
        displayNames = LeoAgentDisplayNameIndex(state: state)
        harnesses = LeoAgentHarnessIndex(state: state)
        // Agents a task event touched after this `/state` was asked for keep
        // their event-driven tasks (the snapshot may predate the event);
        // every other agent takes the snapshot's. No refetch: the events
        // already carry what the snapshot may have missed.
        applyTasks(state: state, eventsSince: taskMark)
        return true
    }

    /// Forgets every snapshot (host switch, reconnect, disconnect), and
    /// with them every activity streak: any fetch still in flight can no
    /// longer apply.
    func resetMetadata() {
        metadataTask?.cancel()
        metadataTask = nil
        metadataInFlight = nil
        cancelMetadataCooldown()
        metadataRefreshPending = false
        metadataAppliedSeq = metadataRequestSeq
        metadata = .empty
        environments = .empty
        appearance = .empty
        briefs = .empty
        displayNames = .empty
        harnesses = .empty
    }

    func cancelMetadataCooldown() {
        metadataCooldownTask?.cancel()
        metadataCooldownTask = nil
    }

    /// Holds the next fetch start back for `metadataFetchCooldown`, then
    /// serves whatever asked meanwhile.
    private func startMetadataCooldown() {
        metadataCooldownTask?.cancel()
        metadataCooldownTask = Task { [weak self, sleeper] in
            do {
                try await sleeper(Self.metadataFetchCooldownNanoseconds)
            } catch is CancellationError {
                return
            } catch {
                Self.logger.error("Leo sidebar metadata cooldown sleep failed: \(String(describing: error), privacy: .public)")
            }
            guard !Task.isCancelled else { return }
            await self?.metadataCooldownFinished()
        }
    }

    private func metadataCooldownFinished() {
        metadataCooldownTask = nil
        if metadataRefreshPending { requestMetadataRefresh() }
    }

    private func startMetadataFetch() {
        metadataRefreshPending = false
        startMetadataCooldown()
        let request = nextMetadataRequest()
        let generation = snapshot.generation
        let dispatchMark = dispatchTree.mark
        let taskMark = taskEventCount
        metadataInFlight = request
        metadataTask = Task { [weak self, activitySource] in
            let state: LeoObservedState?
            do {
                state = try await Self.fetchState(from: activitySource)
            } catch is CancellationError {
                return
            } catch {
                // Leaves what's shown; the next event or refresh asks again.
                Self.logger.error("Leo sidebar metadata fetch failed: \(String(describing: error), privacy: .public)")
                state = nil
            }
            await self?.metadataFetchFinished(state, request: request, generation: generation, dispatchMark: dispatchMark, taskMark: taskMark)
        }
    }

    private func metadataFetchFinished(_ observed: LeoObservedState?, request: Int, generation: Int, dispatchMark: Int, taskMark: Int) {
        // A reset retired this fetch, and a newer one may own the slot.
        guard metadataInFlight == request else { return }
        metadataInFlight = nil
        metadataTask = nil
        let shown = displayedSnapshot
        if let observed, generation == snapshot.generation {
            // An older snapshot is rejected whole, dispatches included.
            if applyMetadata(observed.agents, request: request, generation: generation, taskMark: taskMark) {
                mergeDispatchSnapshot(observed.dispatches, since: dispatchMark, atSeq: observed.seq)
            }
        }
        if displayedSnapshot != shown { emit() }
        if metadataRefreshPending { requestMetadataRefresh() }
    }
}

extension LeoSidebarSnapshot {
    /// Rows with the metadata of their own incarnation. None while
    /// disconnected: the rows are stale, so is what they were doing.
    func overlayingMetadata(_ index: LeoAgentMetadataIndex) -> LeoSidebarSnapshot {
        let rows = connectivity.isDisconnected ? rows.map { $0.withMetadata(nil) } : index.attach(to: rows)
        return LeoSidebarSnapshot(
            rows: rows, connectivity: connectivity, generation: generation,
            listRefreshSucceeded: listRefreshSucceeded, attentionCount: attentionCount, dispatchChildren: dispatchChildren
        )
    }
}
