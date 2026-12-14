import Foundation

@testable import Ghostty
@testable import LeoKit

/// A clock the test advances by hand. `sleep` suspends until `advance` reaches
/// it, and honours cancellation, like the real one.
@MainActor final class LeoStepClock {
    private struct Sleeper {
        let id: UUID
        let wake: TimeInterval
        let continuation: CheckedContinuation<Void, any Error>
    }

    private(set) var now: TimeInterval = 0
    private var sleepers: [Sleeper] = []

    func sleep(_ seconds: TimeInterval) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()); return }
                sleepers.append(Sleeper(id: id, wake: now + seconds, continuation: continuation))
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return }
        sleepers.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    /// Moves time forward, waking each sleeper at its own moment (so a sleeper
    /// that schedules another inside the window is honoured) and letting the
    /// woken work run before time moves on.
    func advance(by seconds: TimeInterval) async {
        let target = now + seconds
        await settle()
        while let next = sleepers.map(\.wake).filter({ $0 <= target }).min() {
            now = max(now, next)
            let due = sleepers.filter { $0.wake <= now }
            sleepers.removeAll { $0.wake <= now }
            for sleeper in due { sleeper.continuation.resume() }
            await settle()
        }
        now = target
    }

    /// Lets queued main-actor work run.
    func settle() async {
        for _ in 0..<30 { await Task.yield() }
    }
}

@MainActor final class LeoFakePresenceSystem: LeoPresenceSystem {
    private let clock: LeoStepClock
    private var lastInputAt: TimeInterval = 0
    var isScreenLocked = false
    private var handler: (@MainActor (LeoPresenceSystemEvent) -> Void)?

    init(clock: LeoStepClock) { self.clock = clock }

    func idleSeconds() -> TimeInterval { clock.now - lastInputAt }
    func userDidInput() { lastInputAt = clock.now }

    func observe(_ changed: @escaping @MainActor (LeoPresenceSystemEvent) -> Void) -> AnyObject {
        handler = changed
        return NSObject()
    }

    func fire(_ event: LeoPresenceSystemEvent) { handler?(event) }
}

/// Events from several fakes in the order they happened.
final class LeoOrderLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var events: [String] { lock.withLock { recorded } }
    func add(_ event: String) { lock.withLock { recorded.append(event) } }
}

/// Records presence calls as "put" / "delete".
actor LeoFakePresenceDaemon: LeoDaemonClient {
    private(set) var calls: [String] = []
    private var failure: (any Error)?
    private let name: String
    private let log: LeoOrderLog?

    init(failure: (any Error)? = nil, name: String = "", log: LeoOrderLog? = nil) {
        self.failure = failure
        self.name = name
        self.log = log
    }

    /// Events in the order they began and ended, for tests that care about overlap.
    private(set) var timeline: [String] = []
    private var holdsPuts = false
    private var heldPuts: [CheckedContinuation<Void, Never>] = []

    /// While held, a PUT parks after it starts until `releasePuts()`.
    func holdPuts() { holdsPuts = true }

    func releasePuts() {
        holdsPuts = false
        heldPuts.forEach { $0.resume() }
        heldPuts = []
    }

    /// Changes what every later request answers: nil makes the daemon support presence, as after `leo update`.
    func setFailure(_ next: (any Error)?) { failure = next }

    /// How many support probes (`GET`) arrived. Kept out of `calls`, which
    /// tracks claims and withdrawals.
    private(set) var probes = 0

    func probePresence() async throws {
        probes += 1
        if let failure { throw failure }
    }

    func putPresence(clientID: UUID, ttl: TimeInterval) async throws {
        calls.append("put")
        timeline.append("put:start")
        log?.add("put:\(name)")
        if holdsPuts { await withCheckedContinuation { heldPuts.append($0) } }
        timeline.append("put:end")
        if let failure { throw failure }
    }

    func deletePresence(clientID: UUID) async throws {
        calls.append("delete")
        timeline.append("delete")
        log?.add("delete:\(name)")
        if let failure { throw failure }
    }

    func listAgents() async throws -> [LeoAgent] { [] }
    func spawn(_ request: LeoSpawnRequest) async throws -> LeoAgent { fatalError() }
    func start(_ name: String) async throws { fatalError() }
    func stop(_ name: String, wakeOnMessage: Bool?) async throws { fatalError() }
    func restart(_ name: String) async throws -> LeoAgent { fatalError() }
    func reset(_ name: String) async throws { fatalError() }
    func setTemplate(_ name: String, template: String) async throws { fatalError() }
    func rename(_ name: String, newName: String) async throws -> LeoAgent { fatalError() }
    func delete(_ name: String, force: Bool?, deleteBranch: Bool?) async throws { fatalError() }
    func deletePlan(_ name: String) async throws -> LeoDeletePlan { fatalError() }
    func logs(_ name: String, lines: Int?) async throws -> String { fatalError() }
}

final class LeoFakeNotificationSettings: LeoNotificationSettingsSource, @unchecked Sendable {
    private let lock = NSLock()
    private var current: LeoAlertPermission

    init(authorized: Bool = true) { current = authorized ? .allowed : .notAllowed }

    var permission: LeoAlertPermission {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    var isAuthorized: Bool {
        get { permission == .allowed }
        set { permission = newValue ? .allowed : .notAllowed }
    }

    func alertPermission() async -> LeoAlertPermission { permission }
}

/// Stands in for IOKit's sleep notification: `sleep()` delivers "the system is
/// about to sleep" and returns once the controller acknowledges it.
final class LeoFakeSleepGate: LeoSleepGating, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (@escaping @Sendable () -> Void) -> Void)?

    func start(_ willSleep: @escaping @Sendable (_ acknowledge: @escaping @Sendable () -> Void) -> Void) {
        lock.withLock { handler = willSleep }
    }

    var isStarted: Bool { lock.withLock { handler != nil } }

    func sleep() async {
        let current = lock.withLock { handler }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            current?({ continuation.resume() })
        }
    }
}
