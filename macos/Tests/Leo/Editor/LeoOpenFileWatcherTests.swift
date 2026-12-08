import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A watched file as the watcher sees it: a version it is based on, and a count of disk checks.
@MainActor
private final class FakeDocument: LeoWatchedDocument {
    let fileID: LeoEditorFileID
    var baseVersion: LeoFileVersion?
    private(set) var checks = 0
    /// While set, a check starts (and is counted) but doesn't finish until `releaseHeld()`.
    var holdsChecks = false
    private var held: [CheckedContinuation<Void, Never>] = []

    init(_ fileID: LeoEditorFileID, base: LeoFileVersion?) {
        self.fileID = fileID
        baseVersion = base
    }

    func checkDisk() async -> LeoEditorDiskCheck {
        checks += 1
        if holdsChecks { await withCheckedContinuation { held.append($0) } }
        return .unchanged
    }

    func releaseHeld() {
        let waiting = held
        held = []
        waiting.forEach { $0.resume() }
    }

    /// The watcher is given its stat by the rig; the document's own is not used.
    func statDisk() async -> LeoWatchStat { .failed }
}

/// The files a watcher stat'ed, in order.
private final class StatLog: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [LeoEditorFileID] = []
    func record(_ id: LeoEditorFileID) { lock.withLock { ids.append(id) } }
    func count(of id: LeoEditorFileID) -> Int { lock.withLock { ids.filter { $0 == id }.count } }
}

/// The clock `now` reads, moved by hand.
private final class NowBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_000)
    var value: Date { lock.withLock { current } }
    func advance(by seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}

/// A file watch the test fires by hand.
private final class FakeSource: LeoFileEventSource, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (LeoFileEvent) -> Void)?
    private var armOutcomes: [Bool]
    private(set) var arms = 0
    private(set) var cancels = 0

    /// `outcomes` are what the first arms report; every arm after them succeeds.
    init(armOutcomes: [Bool] = []) { self.armOutcomes = armOutcomes }

    func arm(_ handler: @escaping @Sendable (LeoFileEvent) -> Void) -> Bool {
        lock.withLock {
            arms += 1
            let outcome = armOutcomes.isEmpty ? true : armOutcomes.removeFirst()
            self.handler = outcome ? handler : nil
            return outcome
        }
    }

    func cancel() {
        lock.withLock {
            cancels += 1
            handler = nil
        }
    }

    func emit(_ event: LeoFileEvent) {
        let current = lock.withLock { handler }
        current?(event)
    }
}

/// The remote stat: scripted answers, a count per file, and optionally a stat that never returns until released.
@MainActor
private final class FakeStat {
    var answers: [LeoEditorFileID: LeoWatchStat] = [:]
    private(set) var calls: [LeoEditorFileID: Int] = [:]
    var holds = false
    private var held: [CheckedContinuation<Void, Never>] = []

    func stat(_ id: LeoEditorFileID) async -> LeoWatchStat {
        calls[id, default: 0] += 1
        if holds { await withCheckedContinuation { held.append($0) } }
        return answers[id] ?? .failed
    }

    func releaseHeld() {
        let waiting = held
        held = []
        waiting.forEach { $0.resume() }
    }
}

/// The watcher, its fakes and the streams that drive it.
@MainActor
private final class Rig {
    let documents = CurrentValueSubject<[any LeoWatchedDocument], Never>([])
    let clock = LeoFiringClock()
    let reachability = CurrentValueSubject<Bool, Never>(true)
    let working = CurrentValueSubject<Bool, Never>(false)
    let activity = CurrentValueSubject<String?, Never>(nil)
    let visibility = PassthroughSubject<Void, Never>()
    let stat = FakeStat()
    let nowBox = NowBox()
    private(set) var sources: [LeoEditorFileID: FakeSource] = [:]
    var armOutcomes: [Bool] = []
    var visible: Set<LeoEditorFileID> = []
    private(set) var watcher: LeoOpenFileWatcher?

    init() {
        watcher = LeoOpenFileWatcher(documents: documents.eraseToAnyPublisher(), dependencies: dependencies)
    }

    var dependencies: LeoOpenFileWatcherDependencies {
        var dependencies = LeoOpenFileWatcherDependencies(
            sleep: { [clock] duration in try await clock.sleep(duration.nanoseconds) },
            makeEventSource: { [unowned self] id in
                guard id.host == .local else { return nil }
                let source = FakeSource(armOutcomes: armOutcomes)
                sources[id] = source
                return source
            },
            stat: { [stat] document in await stat.stat(document.fileID) })
        dependencies.now = { [nowBox] in nowBox.value }
        dependencies.isShownToUser = { [unowned self] id in visible.contains(id) }
        dependencies.visibilityChanges = visibility.eraseToAnyPublisher()
        dependencies.reachability = reachability.eraseToAnyPublisher()
        dependencies.agentWorking = working.eraseToAnyPublisher()
        dependencies.activityLines = activity.eraseToAnyPublisher()
        return dependencies
    }

    func open(_ documents: [FakeDocument]) {
        self.documents.send(documents)
    }

    /// Lets every task the watcher spawned run as far as it can without the clock moving.
    func settle() async {
        for _ in 0..<50 { await Task.yield() }
    }
}

private extension Duration {
    var nanoseconds: UInt64 {
        UInt64(components.seconds) * 1_000_000_000 + UInt64(components.attoseconds / 1_000_000_000)
    }
}

private let second: UInt64 = 1_000_000_000
private let throttle: UInt64 = 500_000_000

private func local(_ name: String) -> LeoEditorFileID { LeoEditorFileID(host: .local, path: "/work/\(name)") }
private func remote(_ name: String) -> LeoEditorFileID { LeoEditorFileID(host: .remote("studio"), path: "/work/\(name)") }
private func version(_ seconds: TimeInterval, size: UInt64 = 10) -> LeoFileVersion {
    LeoFileVersion(modified: Date(timeIntervalSince1970: seconds), size: size)
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoOpenFileWatcherTests {
    // MARK: Local

    @Test
    func localWriteChecksOnce() async throws {
        let rig = Rig()
        let document = FakeDocument(local("a.txt"), base: version(1))
        rig.open([document])

        rig.sources[document.fileID]?.emit(.modified)
        try await until { await MainActor.run { document.checks == 1 } }
        await rig.settle()

        #expect(document.checks == 1)
        #expect(rig.clock.pending(throttle).isEmpty)
    }

    @Test
    func renameReArms() async throws {
        let rig = Rig()
        let document = FakeDocument(local("a.txt"), base: version(1))
        rig.open([document])
        let source = try #require(rig.sources[document.fileID])

        source.emit(.replaced)
        try await until { await MainActor.run { document.checks == 1 } }

        #expect(source.arms == 2)
        // The new descriptor delivers: a write after an atomic save is still seen.
        source.emit(.modified)
        try await until { await MainActor.run { rig.clock.pending(throttle).count == 1 } }
        rig.clock.fire(throttle)
        try await until { await MainActor.run { document.checks == 2 } }
    }

    @Test
    func aWatchOnAnAbsentFileRetriesUntilTheFileIsBack() async throws {
        let rig = Rig()
        rig.armOutcomes = [true, false]
        let document = FakeDocument(local("a.txt"), base: version(1))
        rig.open([document])
        let source = try #require(rig.sources[document.fileID])

        // The leading check ran, and the only sleep waiting is the retry (the throttle's has the same length).
        source.emit(.replaced)
        try await until { await MainActor.run { document.checks == 1 && rig.clock.pending(throttle).count == 1 } }
        #expect(source.arms == 2)

        rig.clock.fire(throttle)
        // Armed again, and the file that came back is checked once the throttle window ends.
        try await until { await MainActor.run { source.arms == 3 && rig.clock.pending(throttle).count == 1 } }
        rig.clock.fire(throttle)
        try await until { await MainActor.run { document.checks == 2 } }
        await rig.settle()
        #expect(rig.clock.pending(throttle).isEmpty)
    }

    @Test
    func anEventAfterTheWindowRunsAtOnce() async throws {
        let rig = Rig()
        let document = FakeDocument(local("a.txt"), base: version(1))
        rig.open([document])
        let source = try #require(rig.sources[document.fileID])
        source.emit(.modified)
        try await until { await MainActor.run { document.checks == 1 } }

        rig.nowBox.advance(by: 0.6)
        source.emit(.modified)

        try await until { await MainActor.run { document.checks == 2 } }
        #expect(rig.clock.pending(throttle).isEmpty)
    }

    @Test
    func anEventDuringACheckTriggersExactlyOneMore() async throws {
        let rig = Rig()
        let document = FakeDocument(local("a.txt"), base: version(1))
        document.holdsChecks = true
        rig.open([document])
        let source = try #require(rig.sources[document.fileID])
        source.emit(.modified)
        try await until { await MainActor.run { document.checks == 1 } }

        for _ in 0..<3 { source.emit(.modified) }
        await rig.settle()
        #expect(document.checks == 1)

        document.holdsChecks = false
        document.releaseHeld()
        try await until { await MainActor.run { rig.clock.pending(throttle).count == 1 } }
        rig.clock.fire(throttle)
        try await until { await MainActor.run { document.checks == 2 } }
        await rig.settle()
        #expect(document.checks == 2)
        #expect(rig.clock.pending(throttle).isEmpty)
    }

    @Test
    func burstThrottledTo500ms() async throws {
        let rig = Rig()
        let document = FakeDocument(local("a.txt"), base: version(1))
        rig.open([document])
        let source = try #require(rig.sources[document.fileID])

        for _ in 0..<5 { source.emit(.modified) }
        // Leading: the first event checks at once. Trailing: the other four wait out the window.
        try await until { await MainActor.run { document.checks == 1 && rig.clock.pending(throttle).count == 1 } }
        await rig.settle()
        #expect(document.checks == 1)

        rig.clock.fire(throttle)
        try await until { await MainActor.run { document.checks == 2 } }
        await rig.settle()
        #expect(document.checks == 2)
        #expect(rig.clock.pending(throttle).isEmpty)
    }

    // MARK: Remote

    @Test
    func remoteVisiblePolls2sHidden10s() async throws {
        let rig = Rig()
        let shown = FakeDocument(remote("shown.txt"), base: version(1))
        let hidden = FakeDocument(remote("hidden.txt"), base: version(1))
        rig.visible = [shown.fileID]
        rig.stat.answers = [shown.fileID: .version(version(2)), hidden.fileID: .version(version(2))]
        rig.open([shown, hidden])
        try await until { await MainActor.run { rig.clock.pending(2 * second).count == 1 && rig.clock.pending(10 * second).count == 1 } }

        rig.clock.fire(2 * second)
        try await until { await MainActor.run { shown.checks == 1 } }
        #expect(rig.stat.calls[hidden.fileID] == nil)
        // Fired again, the visible file's next poll is again 2 s away.
        try await until { await MainActor.run { rig.clock.pending(2 * second).count == 1 } }

        rig.clock.fire(10 * second)
        try await until { await MainActor.run { hidden.checks == 1 } }
        #expect(rig.stat.calls[shown.fileID] == 1)
    }

    @Test
    func aFileThatBecomesVisibleSpeedsUpAndPollsAtOnce() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.stat.answers = [document.fileID: .version(version(2))]
        rig.open([document])
        try await until { await MainActor.run { rig.clock.pending(10 * second).count == 1 } }

        rig.visible = [document.fileID]
        rig.visibility.send()

        try await until { await MainActor.run { document.checks == 1 && rig.clock.pending(2 * second).count == 1 } }
        #expect(rig.clock.pending(10 * second).isEmpty)
    }

    @Test
    func pollsAtOnceOnActivityLineChange() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.stat.answers = [document.fileID: .version(version(2))]
        rig.open([document])
        await rig.settle()
        #expect(rig.stat.calls[document.fileID] == nil)

        rig.activity.send("Editing a.txt")

        try await until { await MainActor.run { document.checks == 1 } }
        #expect(rig.stat.calls[document.fileID] == 1)
    }

    @Test
    func pollsAtOnceWhenAgentLeavesWorking() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.stat.answers = [document.fileID: .version(version(2))]
        rig.open([document])

        rig.working.send(true)
        await rig.settle()
        #expect(rig.stat.calls[document.fileID] == nil)

        rig.working.send(false)
        try await until { await MainActor.run { document.checks == 1 } }
    }

    @Test
    func noPollWhileDisconnected() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.visible = [document.fileID]
        rig.stat.answers = [document.fileID: .version(version(2))]
        rig.open([document])
        try await until { await MainActor.run { rig.clock.pending(2 * second).count == 1 } }

        rig.reachability.send(false)
        await rig.settle()
        rig.clock.fire(2 * second)
        rig.activity.send("Editing a.txt")
        rig.working.send(true)
        rig.working.send(false)
        await rig.settle()
        #expect(rig.stat.calls[document.fileID] == nil)
        #expect(rig.clock.pending(2 * second).isEmpty)

        // Back: whatever changed while it was away is looked for at once, and polling resumes.
        rig.reachability.send(true)
        try await until { await MainActor.run { document.checks == 1 && rig.clock.pending(2 * second).count == 1 } }
    }

    @Test
    func oneInFlightStatPerDocument() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.stat.answers = [document.fileID: .version(version(2))]
        rig.stat.holds = true
        rig.open([document])

        rig.activity.send("one")
        try await until { await MainActor.run { rig.stat.calls[document.fileID] == 1 } }
        rig.activity.send("two")
        rig.activity.send("three")
        await rig.settle()
        #expect(rig.stat.calls[document.fileID] == 1)

        rig.stat.holds = false
        rig.stat.releaseHeld()
        try await until { await MainActor.run { document.checks == 1 } }
        rig.activity.send("four")
        try await until { await MainActor.run { rig.stat.calls[document.fileID] == 2 } }
    }

    @Test
    func unchangedVersionSkipsCheckDisk() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.stat.answers = [document.fileID: .version(version(1))]
        rig.open([document])

        rig.activity.send("one")
        try await until { await MainActor.run { rig.stat.calls[document.fileID] == 1 } }
        await rig.settle()
        #expect(document.checks == 0)

        rig.stat.answers[document.fileID] = .version(version(2))
        rig.activity.send("two")
        try await until { await MainActor.run { document.checks == 1 } }
    }

    @Test
    func aVersionAlreadyCheckedIsNotCheckedAgain() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.stat.answers = [document.fileID: .version(version(2))]
        rig.open([document])

        rig.activity.send("one")
        try await until { await MainActor.run { document.checks == 1 } }
        // The buffer stays on its old base (a conflict is up), so the version differs from it for good.
        rig.activity.send("two")
        try await until { await MainActor.run { rig.stat.calls[document.fileID] == 2 } }
        await rig.settle()

        #expect(document.checks == 1)
    }

    @Test
    func aFailedStatChecksNothing() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.stat.answers = [document.fileID: .failed]
        rig.open([document])

        rig.activity.send("one")
        try await until { await MainActor.run { rig.stat.calls[document.fileID] == 1 } }
        await rig.settle()

        #expect(document.checks == 0)
    }

    @Test
    func aVanishedFileIsChecked() async throws {
        let rig = Rig()
        let document = FakeDocument(remote("a.txt"), base: version(1))
        rig.stat.answers = [document.fileID: .absent]
        rig.open([document])

        rig.activity.send("one")

        try await until { await MainActor.run { document.checks == 1 } }
    }

    // MARK: Documents coming and going

    @Test
    func closingADocumentCancelsItsWatchAndPoll() async throws {
        let rig = Rig()
        let file = FakeDocument(local("a.txt"), base: version(1))
        let polled = FakeDocument(remote("b.txt"), base: version(1))
        rig.visible = [polled.fileID]
        rig.open([file, polled])
        let source = try #require(rig.sources[file.fileID])
        try await until { await MainActor.run { rig.clock.pending(2 * second).count == 1 } }

        rig.open([])

        #expect(source.cancels == 1)
        #expect(rig.clock.pending(2 * second).isEmpty)
        source.emit(.modified)
        await rig.settle()
        #expect(file.checks == 0)
    }

    @Test
    func droppingTheWatcherClosesEveryWatch() async throws {
        var rig: Rig? = Rig()
        let document = FakeDocument(local("a.txt"), base: version(1))
        rig?.open([document])
        let source = try #require(rig?.sources[document.fileID])

        rig = nil

        #expect(source.cancels == 1)
    }

    @Test
    func followsStoreOpenAndClose() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = Rig()
            let store = LeoEditorDocumentStore()
            let followed = LeoOpenFileWatcher(store: store, dependencies: rig.dependencies)
            let view = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            let path = try sandbox.file("a.txt", "a")
            let id = LeoEditorFileID(host: .local, path: path)

            try await view.open(id)
            let source = try #require(rig.sources[id])
            #expect(source.arms == 1)

            await view.release()
            #expect(source.cancels == 1)
            followed.stop()
        }
    }

    // MARK: A real pane's tabs

    /// A watcher on `pane`'s store the way the runtime builds one, minus the window: every document
    /// is polled, and a file is visible when a selected tab shows it.
    private func paneWatcher(_ pane: LeoRowPane, clock: LeoFiringClock, statLog: StatLog = StatLog(), windowState: CurrentValueSubject<LeoWindowVisibility, Never>? = nil) -> LeoOpenFileWatcher {
        let windowState = windowState ?? CurrentValueSubject(LeoWindowVisibility(isUnoccluded: true, isMiniaturized: false))
        let windowChanges = windowState.dropFirst().map { _ in }
        var dependencies = LeoOpenFileWatcherDependencies(
            sleep: { duration in try await clock.sleep(duration.nanoseconds) },
            makeEventSource: { _ in nil },
            stat: { document in
                statLog.record(document.fileID)
                return .failed
            })
        dependencies.isShownToUser = { [weak pane] id in
            guard let pane else { return false }
            return LeoRuntime.isShown(id, in: pane, window: windowState.value)
        }
        dependencies.visibilityChanges = LeoRuntime.visibilityChanges(of: pane).merge(with: windowChanges).eraseToAnyPublisher()
        return LeoOpenFileWatcher(store: pane.tabs.store, dependencies: dependencies)
    }

    @Test
    func aRemoteFileOpenedInAVisibleTabPollsEvery2s() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let clock = LeoFiringClock()
            let watcher = paneWatcher(pane, clock: clock)
            let path = try sandbox.file("a.txt", "a")

            try await pane.tabs.open(LeoEditorFileID(host: .remote("studio"), path: path))

            // The store announces the document before the tab holds it; the watcher still ends up quick.
            try await until { await MainActor.run { clock.pending(2 * second).count == 1 && clock.pending(10 * second).isEmpty } }
            watcher.stop()
            await pane.release()
        }
    }

    @Test
    func aTabRetargetedToARemoteFilePollsEvery2s() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let clock = LeoFiringClock()
            let watcher = paneWatcher(pane, clock: clock)
            let first = LeoEditorFileID(host: .remote("studio"), path: try sandbox.file("a.txt", "a"))
            let next = LeoEditorFileID(host: .remote("studio"), path: try sandbox.file("b.txt", "b"))
            try await pane.tabs.open(first)
            try await until { await MainActor.run { clock.pending(2 * second).count == 1 } }

            // The selected tab takes another file: the store announces it before the tab holds it,
            // and the tab itself is still the selected one.
            let tab = try #require(pane.tabs.selected)
            try await tab.open(next)

            try await until { await MainActor.run { tab.document?.fileID == next } }
            try await until { await MainActor.run { clock.pending(2 * second).count == 1 && clock.pending(10 * second).isEmpty } }
            watcher.stop()
            await pane.release()
        }
    }

    @Test
    func selectingATabInTheSecondaryGroupPollsItsFileAtOnce() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let clock = LeoFiringClock()
            let statLog = StatLog()
            let watcher = paneWatcher(pane, clock: clock, statLog: statLog)
            func file(_ name: String) throws -> LeoEditorFileID {
                LeoEditorFileID(host: .remote("studio"), path: try sandbox.file(name, name))
            }
            let (primary, hiddenLater, shownFirst) = (try file("p.txt"), try file("x.txt"), try file("y.txt"))
            try await pane.tabs.open(primary)
            try await pane.openToSide(hiddenLater)
            let group = try #require(pane.secondary)
            try await group.open(shownFirst)
            // y.txt took the selection: p.txt and y.txt are shown, x.txt is not.
            try await until { await MainActor.run { clock.pending(2 * second).count == 2 && clock.pending(10 * second).count == 1 } }
            let polledBefore = statLog.count(of: hiddenLater)

            group.select(try #require(group.tab(for: hiddenLater)), focusing: false)

            // x.txt is shown now: it speeds up and is looked at straight away.
            try await until { await MainActor.run { statLog.count(of: hiddenLater) > polledBefore } }
            try await until { await MainActor.run { clock.pending(2 * second).count == 2 && clock.pending(10 * second).count == 1 } }
            watcher.stop()
            await pane.release()
        }
    }

    // MARK: A real window's visibility

    private func windowState(unoccluded: Bool = true) -> CurrentValueSubject<LeoWindowVisibility, Never> {
        CurrentValueSubject(LeoWindowVisibility(isUnoccluded: unoccluded, isMiniaturized: false))
    }

    @Test
    func aRemoteFileInAVisibleWindowThatIsNeitherKeyNorMainPollsEvery2s() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let clock = LeoFiringClock()
            let watcher = paneWatcher(pane, clock: clock, windowState: windowState())

            try await pane.tabs.open(LeoEditorFileID(host: .remote("studio"), path: try sandbox.file("a.txt", "a")))

            try await until { await MainActor.run { clock.pending(2 * second).count == 1 && clock.pending(10 * second).isEmpty } }
            watcher.stop()
            await pane.release()
        }
    }

    @Test
    func occludingTheWindowSlowsThePollAndRevealingItStatsAtOnce() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let clock = LeoFiringClock()
            let statLog = StatLog()
            let window = windowState()
            let watcher = paneWatcher(pane, clock: clock, statLog: statLog, windowState: window)
            let id = LeoEditorFileID(host: .remote("studio"), path: try sandbox.file("a.txt", "a"))
            try await pane.tabs.open(id)
            try await until { await MainActor.run { clock.pending(2 * second).count == 1 } }

            window.value.isUnoccluded = false
            try await until { await MainActor.run { clock.pending(10 * second).count == 1 && clock.pending(2 * second).isEmpty } }

            let polledBefore = statLog.count(of: id)
            window.value.isUnoccluded = true
            try await until { await MainActor.run { statLog.count(of: id) > polledBefore } }
            try await until { await MainActor.run { clock.pending(2 * second).count == 1 && clock.pending(10 * second).isEmpty } }
            watcher.stop()
            await pane.release()
        }
    }
}
