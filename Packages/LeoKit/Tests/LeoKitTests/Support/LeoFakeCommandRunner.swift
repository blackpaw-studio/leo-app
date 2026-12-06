import Foundation

@testable import LeoKit

/// A one-shot async gate: `wait()` suspends until `open()`, no sleeps involved.
actor LeoTestGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters = []
        for waiter in pending { waiter.resume() }
    }
}

/// A scripted `LeoCommandRunner` that records every command it is handed.
/// The handler decides each outcome and may suspend on a `LeoTestGate`.
actor LeoFakeCommandRunner: LeoCommandRunner {
    typealias Handler = @Sendable (LeoCommand) async throws(LeoCommandError) -> LeoCommandResult

    private(set) var commands: [LeoCommand] = []
    private let handler: Handler
    private var countWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    init(_ handler: @escaping Handler) { self.handler = handler }

    /// A runner that answers every command with exit 0 and empty output.
    static func succeeding() -> LeoFakeCommandRunner {
        LeoFakeCommandRunner { _ in LeoCommandResult(status: 0, stdout: Data(), stderr: "") }
    }

    func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
        commands.append(command)
        let ready = countWaiters.filter { commands.count >= $0.count }
        countWaiters.removeAll { commands.count >= $0.count }
        for waiter in ready { waiter.continuation.resume() }
        return try await handler(command)
    }

    /// Suspends until at least `count` commands have started.
    func waitForCommands(_ count: Int) async {
        if commands.count >= count { return }
        await withCheckedContinuation { countWaiters.append((count, $0)) }
    }
}

extension LeoCommandResult {
    static func ok(_ stdout: String = "", status: Int32 = 0, stderr: String = "") -> LeoCommandResult {
        LeoCommandResult(status: status, stdout: Data(stdout.utf8), stderr: stderr)
    }
}

/// Runs a typed-throwing runner call and returns its outcome as a `Result`, so a test
/// can compare the `LeoCommandError` it threw.
func leoCapture<Success: Sendable>(
    _ body: () async throws(LeoCommandError) -> Success
) async -> Result<Success, LeoCommandError> {
    do throws(LeoCommandError) { return .success(try await body()) } catch { return .failure(error) }
}

extension Result where Failure: Equatable {
    func isFailure(_ expected: Failure) -> Bool {
        if case .failure(let error) = self { return error == expected }
        return false
    }
}

extension Result {
    var isSuccess: Bool { if case .success = self { return true } else { return false } }
}
