import Combine
import Foundation
import LeoKit

/// Saves the documents whose save waited for their machine
/// (`LeoEditorDocument.isPendingSave`) once it reconnects (agent-edit spec;
/// plan decision 8). One per app, owned by `LeoRuntime`; every row's
/// document store registers with it, weakly.
///
/// When a machine goes from not connected to connected, its pending
/// documents save one at a time (stores in the order they registered, each
/// store's documents by path), each through the document's own conflict
/// check (`savePending`): written when the file is unchanged, the conflict
/// or deleted banner when it isn't. A document's SFTP access survives the
/// drop: it opens a fresh session over the restored tunnel on its next
/// operation, so nothing is re-made here. A machine that reconnects again
/// while its run is under way gets one more pass once it ends; one that
/// drops again stops the run, the rest waiting for the next reconnect.
@MainActor final class LeoPendingSaveCoordinator {
    private struct WeakStore {
        weak var store: LeoEditorDocumentStore?
    }

    private var stores: [WeakStore] = []
    private var connected: Set<LeoHostID> = []
    private var runs: [LeoHostID: Task<Void, Never>] = [:]
    private var rerun: Set<LeoHostID> = []
    private var subscription: AnyCancellable?

    /// `connectedHosts`: the machines connected now, as it changes
    /// (`connectedHostsFeed`). Delivered on the main actor.
    init(connectedHosts: AnyPublisher<Set<LeoHostID>, Never>) {
        subscription = connectedHosts.sink { [weak self] hosts in self?.update(hosts) }
    }

    /// The machines in `.connected`, from the registry's states.
    static func connectedHostsFeed(_ states: AnyPublisher<[LeoHostID: LeoHostConnectionState], Never>) -> AnyPublisher<Set<LeoHostID>, Never> {
        states.map { states in
            Set(states.compactMap { host, state in if case .connected = state { host } else { nil } })
        }
        .removeDuplicates()
        .eraseToAnyPublisher()
    }

    /// Adds `store`'s documents to what reconnects save (once, however
    /// often it registers). Held weakly: a store that goes is forgotten.
    /// Its documents also learn which machines are connected: only a save to
    /// one that isn't goes pending.
    func register(_ store: LeoEditorDocumentStore) {
        stores.removeAll { $0.store == nil || $0.store === store }
        stores.append(WeakStore(store: store))
        store.isHostConnected = { [weak self] host in self?.connected.contains(host) ?? false }
    }

    /// Waits until no machine's run is under way.
    func waitUntilIdle() async {
        while let run = runs.values.first { await run.value }
    }

    private func update(_ hosts: Set<LeoHostID>) {
        let reconnected = hosts.subtracting(connected)
        connected = hosts
        for host in reconnected { start(host) }
    }

    private func start(_ host: LeoHostID) {
        guard runs[host] == nil else {
            rerun.insert(host)
            return
        }
        runs[host] = Task { [weak self] in await self?.run(host) }
    }

    private func run(_ host: LeoHostID) async {
        repeat {
            rerun.remove(host)
            await savePending(on: host)
        } while rerun.contains(host)
        runs[host] = nil
    }

    /// One document at a time; stops once the machine is gone again.
    private func savePending(on host: LeoHostID) async {
        for document in pendingDocuments(on: host) {
            guard connected.contains(host) else { return }
            if await document.savePending() == .pending { return }
        }
    }

    private func pendingDocuments(on host: LeoHostID) -> [LeoEditorDocument] {
        stores.removeAll { $0.store == nil }
        var seen = Set<ObjectIdentifier>()
        return stores.compactMap(\.store).flatMap(\.documents).filter { document in
            document.fileID.host == host && document.isPendingSave && seen.insert(ObjectIdentifier(document)).inserted
        }
    }
}
