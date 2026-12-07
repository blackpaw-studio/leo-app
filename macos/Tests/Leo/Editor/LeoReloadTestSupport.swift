import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A clock the test moves by hand: `now` stands still until `advance`, and
/// a sleep wakes once `advance` has carried `now` past its deadline. A
/// cancelled sleep leaves at once.
final class LeoManualClock: @unchecked Sendable {
    private struct Sleeper {
        let deadline: Date
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var current: Date
    private var sleepers: [Int: Sleeper] = [:]
    private var cancelledEarly: Set<Int> = []
    private var nextID = 0

    init(start: Date = Date(timeIntervalSinceReferenceDate: 800_000_000)) {
        current = start
    }

    var now: Date { lock.withLock { current } }

    /// Sleeps still waiting.
    var pendingCount: Int { lock.withLock { sleepers.count } }

    var reloadClock: LeoReloadClock {
        LeoReloadClock(now: { [self] in now }, sleep: { [self] in try await sleep($0) })
    }

    func sleep(_ duration: Duration) async throws {
        let (id, deadline) = lock.withLock { () -> (Int, Date) in
            defer { nextID += 1 }
            return (nextID, current.addingTimeInterval(TimeInterval(duration.components.seconds) + TimeInterval(duration.components.attoseconds) / 1e18))
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let cancelled = lock.withLock { () -> Bool in
                    if cancelledEarly.remove(id) != nil { return true }
                    sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    return false
                }
                if cancelled { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let sleeper = lock.withLock { () -> Sleeper? in
                guard let sleeper = sleepers.removeValue(forKey: id) else { cancelledEarly.insert(id); return nil }
                return sleeper
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Whether a sleep waits that lasts at least `seconds` past `now`.
    func hasSleep(lasting seconds: TimeInterval) -> Bool {
        lock.withLock { sleepers.values.contains { $0.deadline.timeIntervalSince(current) >= seconds } }
    }

    /// Waits until a sleep lasting at least `seconds` is registered: a task
    /// started on the main actor registers its sleep only once it runs.
    func waitForSleep(lasting seconds: TimeInterval) async throws {
        try await until("a \(seconds) s sleep") { self.hasSleep(lasting: seconds) }
    }

    /// Moves `now` on by `seconds` and wakes every sleep now due.
    func advance(by seconds: TimeInterval) {
        let due = lock.withLock { () -> [Sleeper] in
            current = current.addingTimeInterval(seconds)
            let due = sleepers.filter { $0.value.deadline <= current }
            due.keys.forEach { sleepers.removeValue(forKey: $0) }
            return Array(due.values)
        }
        due.forEach { $0.continuation.resume() }
    }
}

/// An open local document shown in a windowed view, with a reload presenter
/// on that view and a hand-moved clock: the agent writes with `write`, and
/// the watcher's check is `agentWrites`.
@MainActor
final class LeoReloadFixture {
    static let label = LeoAgentEditLabel(agent: "Rocket", machine: "This Mac")

    let sandbox: LeoFileSandbox
    let path: String
    let document: LeoEditorDocument
    let rig: LeoProjectionTestRig
    let clock = LeoManualClock()
    let presenter: LeoReloadPresenter

    private init(sandbox: LeoFileSandbox, path: String, document: LeoEditorDocument) {
        self.sandbox = sandbox
        self.path = path
        self.document = document
        rig = LeoProjectionTestRig(document.buffer)
        presenter = LeoReloadPresenter(textView: rig.textView, clock: clock.reloadClock, label: { LeoReloadFixture.label })
        presenter.bind(document)
        rig.layOut()
    }

    /// Lines `line 0\n` … `line <count - 1>\n`.
    static func numbered(_ count: Int) -> [String] {
        (0..<count).map { "line \($0)\n" }
    }

    static func run(
        _ lines: [String], policy: LeoEditorContentPolicy = .default, _ body: (LeoReloadFixture) async throws -> Void
    ) async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let path = try sandbox.file("a.txt", lines.joined())
            let document = try await LeoEditorDocument.open(LeoEditorFileID(host: .local, path: path), access: access, policy: policy)
            let fixture = LeoReloadFixture(sandbox: sandbox, path: path, document: document)
            defer { fixture.rig.close() }
            try await body(fixture)
            fixture.presenter.bind(nil)
            await document.close()
        }
    }

    /// The agent writes `lines`, and the disk check that follows reloads them.
    @discardableResult
    func agentWrites(_ lines: [String]) async throws -> LeoReloadReport {
        try sandbox.file("a.txt", lines.joined())
        let report = try #require(await document.checkDisk().report)
        rig.layOut()
        return report
    }

    /// Puts the caret on `line` at `column` (0-based).
    func caret(line: Int, column: Int = 0) {
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: line) + column, length: 0))
        rig.layOut()
    }

    var caretLine: Int { document.buffer.lineIndex.line(at: rig.textView.selectedRange().location) }
}
