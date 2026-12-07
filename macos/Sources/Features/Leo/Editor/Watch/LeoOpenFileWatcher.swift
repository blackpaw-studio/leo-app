import Combine
import Foundation
import LeoKit

/// Watches a row's open documents for changes made outside the editor (an agent writing the file)
/// and asks each one to `checkDisk()` when its file moved.
///
/// - **Local files** are watched through a `LeoFileEventSource` (a `DispatchSource`). An atomic save
///   deletes or renames the path, which ends the watch, so a `.replaced` event arms it again.
/// - **Remote files** are stat'ed: every 2 s while a key or main window shows them, every 10 s
///   otherwise, at once when the agent's activity line changes or it stops Working, never while the
///   machine is unreachable, and never two stats of one file at a time.
/// - **Throttle:** a document runs at most one check per 500 ms: leading, then trailing.
///
/// It follows the documents it is given as tabs open and close. Its watches end with `stop()` or
/// when it is released, which closes every descriptor.
@MainActor final class LeoOpenFileWatcher {
    private typealias Dependencies = LeoOpenFileWatcherDependencies

    /// What a stat said, for remembering which version a check was asked for.
    private struct Seen: Equatable {
        let version: LeoFileVersion?
    }

    /// One document's watch. Only the main actor touches it, except `stop()`, which the registry's
    /// `deinit` may call from anywhere once nothing else can: it only cancels.
    private final class Watch: @unchecked Sendable {
        let document: any LeoWatchedDocument
        let source: (any LeoFileEventSource)?
        var poll: Task<Void, Never>?
        var pollInterval: Duration?
        var isStatInFlight = false
        var rearm: Task<Void, Never>?
        var trailing: Task<Void, Never>?
        var isChecking = false
        var wantsAnotherCheck = false
        var lastCheck: Date?
        /// The version the next check is for, when a poll asked for it.
        var pendingSeen: Seen?
        /// The version the last completed check was for: the same version needs no second look.
        var lastHandled: Seen?

        init(document: any LeoWatchedDocument, source: (any LeoFileEventSource)?) {
            self.document = document
            self.source = source
        }

        func stop() {
            poll?.cancel()
            rearm?.cancel()
            trailing?.cancel()
            source?.cancel()
        }
    }

    /// The watches, in a holder whose `deinit` stops them (a main-actor class's own can't).
    private final class Registry: @unchecked Sendable {
        var watches: [LeoEditorFileID: Watch] = [:]

        deinit {
            watches.values.forEach { $0.stop() }
        }
    }

    private let dependencies: Dependencies
    private let registry = Registry()
    private var subscriptions: Set<AnyCancellable> = []
    private var isReachable = true
    private var wasWorking = false

    init(documents: AnyPublisher<[any LeoWatchedDocument], Never>, dependencies: LeoOpenFileWatcherDependencies) {
        self.dependencies = dependencies
        dependencies.reachability.removeDuplicates().sink { [weak self] in self?.reachabilityChanged($0) }.store(in: &subscriptions)
        dependencies.activityLines.removeDuplicates().sink { [weak self] _ in self?.pollRemote() }.store(in: &subscriptions)
        dependencies.agentWorking.removeDuplicates().sink { [weak self] working in self?.agentWorkingChanged(working) }.store(in: &subscriptions)
        dependencies.visibilityChanges.sink { [weak self] in self?.visibilityChanged() }.store(in: &subscriptions)
        documents.sink { [weak self] in self?.follow($0) }.store(in: &subscriptions)
    }

    convenience init(store: LeoEditorDocumentStore, dependencies: LeoOpenFileWatcherDependencies) {
        self.init(
            documents: store.documentsDidChange.map { $0 as [any LeoWatchedDocument] }.eraseToAnyPublisher(),
            dependencies: dependencies)
    }

    /// Ends every watch and poll now, closing the descriptors. The watcher then watches nothing more.
    func stop() {
        subscriptions.removeAll()
        registry.watches.values.forEach { $0.stop() }
        registry.watches = [:]
    }

    // MARK: - Following documents

    private func follow(_ documents: [any LeoWatchedDocument]) {
        let wanted = Dictionary(documents.map { ($0.fileID, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, watch) in registry.watches where wanted[id] !== watch.document {
            watch.stop()
            registry.watches[id] = nil
        }
        for (id, document) in wanted where registry.watches[id] == nil { begin(document, at: id) }
    }

    private func begin(_ document: any LeoWatchedDocument, at id: LeoEditorFileID) {
        let watch = Watch(document: document, source: dependencies.makeEventSource(id))
        registry.watches[id] = watch
        if watch.source != nil {
            arm(watch)
        } else {
            startPolling(watch, pollingAtOnce: false)
        }
    }

    // MARK: - Local events

    private func arm(_ watch: Watch) {
        guard let source = watch.source else { return }
        let armed = source.arm { [weak self, weak watch] event in
            Task { @MainActor in
                guard let self, let watch else { return }
                self.handle(event, for: watch)
            }
        }
        if !armed { retryArming(watch) }
    }

    private func handle(_ event: LeoFileEvent, for watch: Watch) {
        guard isCurrent(watch) else { return }
        if event == .replaced { arm(watch) }
        requestCheck(watch, seen: nil)
    }

    /// The path is absent (deleted, or between the two halves of a rename): look again until it is back,
    /// then check it, since whatever came back is new to the buffer.
    private func retryArming(_ watch: Watch) {
        watch.rearm?.cancel()
        let sleep = dependencies.sleep
        watch.rearm = Task { @MainActor [weak self, weak watch] in
            while !Task.isCancelled {
                do { try await sleep(Dependencies.rearmInterval) } catch { return }
                guard let self, let watch, isCurrent(watch), let source = watch.source else { return }
                let armed = source.arm { [weak self, weak watch] event in
                    Task { @MainActor in
                        guard let self, let watch else { return }
                        self.handle(event, for: watch)
                    }
                }
                if armed {
                    requestCheck(watch, seen: nil)
                    return
                }
            }
        }
    }

    // MARK: - Remote polling

    private func startPolling(_ watch: Watch, pollingAtOnce: Bool) {
        watch.poll?.cancel()
        watch.poll = nil
        watch.pollInterval = nil
        guard isReachable else { return }
        let id = watch.document.fileID
        let interval = dependencies.isVisibleInKeyOrMain(id) ? Dependencies.visibleInterval : Dependencies.hiddenInterval
        watch.pollInterval = interval
        let sleep = dependencies.sleep
        watch.poll = Task { @MainActor [weak self, weak watch] in
            if pollingAtOnce, let self, let watch { await poll(watch) }
            while !Task.isCancelled {
                do { try await sleep(interval) } catch { return }
                guard let self, let watch else { return }
                await poll(watch)
            }
        }
    }

    /// One stat, and a check when it shows a version the buffer isn't based on and no check has seen yet.
    private func poll(_ watch: Watch) async {
        guard isReachable, !watch.isStatInFlight else { return }
        let id = watch.document.fileID
        watch.isStatInFlight = true
        let result = await dependencies.stat(id)
        watch.isStatInFlight = false
        guard isReachable, isCurrent(watch) else { return }
        let seen: Seen
        switch result {
        case .failed: return
        case .absent: seen = Seen(version: nil)
        case .version(let version): seen = Seen(version: version)
        }
        if let handled = watch.lastHandled {
            guard handled != seen else { return }
        } else if seen.version == watch.document.baseVersion {
            return
        }
        requestCheck(watch, seen: seen)
    }

    private func pollRemote() {
        for watch in remoteWatches() {
            Task { @MainActor [weak self, weak watch] in
                guard let self, let watch else { return }
                await poll(watch)
            }
        }
    }

    private func remoteWatches() -> [Watch] {
        registry.watches.values.filter { $0.source == nil }
    }

    private func reachabilityChanged(_ reachable: Bool) {
        isReachable = reachable
        for watch in remoteWatches() {
            if reachable {
                startPolling(watch, pollingAtOnce: true)
            } else {
                watch.poll?.cancel()
                watch.poll = nil
                watch.pollInterval = nil
            }
        }
    }

    private func agentWorkingChanged(_ working: Bool) {
        defer { wasWorking = working }
        if wasWorking, !working { pollRemote() }
    }

    /// A window's key, main or visible state moved, or a tab was shown or hidden: a file whose
    /// poll speed changed starts again at its new speed, polling at once if it just became quick.
    private func visibilityChanged() {
        guard isReachable else { return }
        for watch in remoteWatches() {
            let interval = dependencies.isVisibleInKeyOrMain(watch.document.fileID) ? Dependencies.visibleInterval : Dependencies.hiddenInterval
            guard interval != watch.pollInterval else { continue }
            startPolling(watch, pollingAtOnce: interval == Dependencies.visibleInterval)
        }
    }

    // MARK: - Throttled checks

    private func isCurrent(_ watch: Watch) -> Bool {
        registry.watches[watch.document.fileID] === watch
    }

    /// Runs `checkDisk` for `watch`: now if its last one is over 500 ms old, else once when that window ends.
    private func requestCheck(_ watch: Watch, seen: Seen?) {
        guard isCurrent(watch) else { return }
        if let seen { watch.pendingSeen = seen }
        if watch.isChecking {
            watch.wantsAnotherCheck = true
            return
        }
        guard watch.trailing == nil else { return }
        let elapsed = watch.lastCheck.map { dependencies.now().timeIntervalSince($0) }
        let window = Double(Dependencies.throttle.components.seconds) + Double(Dependencies.throttle.components.attoseconds) / 1e18
        guard let elapsed, elapsed < window else {
            runCheck(watch)
            return
        }
        let sleep = dependencies.sleep
        watch.trailing = Task { @MainActor [weak self, weak watch] in
            do { try await sleep(.seconds(window - elapsed)) } catch { return }
            guard let self, let watch else { return }
            watch.trailing = nil
            runCheck(watch)
        }
    }

    private func runCheck(_ watch: Watch) {
        guard isCurrent(watch) else { return }
        watch.isChecking = true
        watch.lastCheck = dependencies.now()
        let seen = watch.pendingSeen
        watch.pendingSeen = nil
        let document = watch.document
        Task { @MainActor [weak self, weak watch] in
            let result = await document.checkDisk()
            guard let watch else { return }
            watch.isChecking = false
            if result != .failed, let seen { watch.lastHandled = seen }
            guard watch.wantsAnotherCheck else { return }
            watch.wantsAnotherCheck = false
            self?.requestCheck(watch, seen: nil)
        }
    }
}
