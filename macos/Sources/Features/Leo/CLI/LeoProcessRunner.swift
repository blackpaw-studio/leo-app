import Darwin
import Foundation
import LeoKit

struct LeoProcessResult: Equatable, Sendable {
    let stdout: Data
    let stderr: Data
    let status: Int32
}

protocol LeoProcessRunning: Sendable {
    func run(executable: String, arguments: [String], timeout: TimeInterval) async throws -> LeoProcessResult
    /// `environment` entries override the inherited environment for the child.
    func run(executable: String, arguments: [String], environment: [String: String], timeout: TimeInterval) async throws -> LeoProcessResult
    /// `run` for a child that must not outlive its caller: cancelling the task
    /// terminates it, and the call throws `CancellationError` once it is gone.
    func runTerminatingOnCancel(executable: String, arguments: [String], timeout: TimeInterval) async throws -> LeoProcessResult
}

extension LeoProcessRunning {
    /// Runners with no child of their own (test fakes) just run.
    func runTerminatingOnCancel(executable: String, arguments: [String], timeout: TimeInterval) async throws -> LeoProcessResult {
        try await run(executable: executable, arguments: arguments, timeout: timeout)
    }

    /// Runners that can't set a child environment ignore it.
    func run(executable: String, arguments: [String], environment _: [String: String], timeout: TimeInterval) async throws -> LeoProcessResult {
        try await run(executable: executable, arguments: arguments, timeout: timeout)
    }
}

/// Runs an action after a delay in seconds: when a timeout fires and
/// escalates. A seam for tests that step the escalation by hand; the app
/// uses a global dispatch queue.
struct LeoProcessScheduler: Sendable {
    let after: @Sendable (TimeInterval, @escaping @Sendable () -> Void) -> Void

    static let dispatch = LeoProcessScheduler { delay, action in
        DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: action)
    }
}

struct LeoProcessRunner: LeoProcessRunning {
    private let scheduler: LeoProcessScheduler

    init(scheduler: LeoProcessScheduler = .dispatch) {
        self.scheduler = scheduler
    }

    func run(executable: String, arguments: [String], timeout: TimeInterval = 30) async throws -> LeoProcessResult {
        try await run(executable: executable, arguments: arguments, environment: [:], timeout: timeout)
    }

    func run(executable: String, arguments: [String], environment: [String: String], timeout: TimeInterval) async throws -> LeoProcessResult {
        try await run(
            executable: executable, arguments: arguments, environment: environment, timeout: timeout,
            state: LeoProcessRunState(scheduler: scheduler)
        )
    }

    func runTerminatingOnCancel(executable: String, arguments: [String], timeout: TimeInterval) async throws -> LeoProcessResult {
        let state = LeoProcessRunState(scheduler: scheduler)
        return try await withTaskCancellationHandler {
            try await run(executable: executable, arguments: arguments, environment: [:], timeout: timeout, state: state)
        } onCancel: {
            state.cancel()
        }
    }

    private func run(
        executable: String, arguments: [String], environment: [String: String], timeout: TimeInterval, state: LeoProcessRunState
    ) async throws -> LeoProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            state.begin(continuation)
            DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            if !environment.isEmpty {
                process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
            }
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            process.terminationHandler = { process in
                state.finished(status: process.terminationStatus)
            }
            state.startTimeout(after: timeout, process: process)
            do {
                try state.launch(process)
            } catch is CancellationError {
                state.failed(CancellationError())
                return
            } catch {
                state.failed(LeoDaemonError.transport("Cannot run \(executable): \(error.localizedDescription)"))
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                state.read(stdout.fileHandleForReading, isStandardOutput: true)
            }
            DispatchQueue.global(qos: .userInitiated).async {
                state.read(stderr.fileHandleForReading, isStandardOutput: false)
            }
            }
        }
    }
}

/// `timeout` only sends SIGTERM. A child that ignores it (or a grandchild
/// that keeps inherited stdout/stderr pipes open after the direct child
/// exits) must never hang this call forever: `startTimeout` escalates to
/// SIGKILL 1s after the original deadline, then -- regardless of whether the
/// pipes have reached EOF yet -- force-completes 1s after that. The pipe
/// readers keep draining on their own background dispatches either way;
/// forced completion just stops waiting on them.
private final class LeoProcessRunState: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<LeoProcessResult, Error>?
    private let scheduler: LeoProcessScheduler
    private var stdout = Data()
    private var stderr = Data()
    private var readersRemaining = 2
    private var status: Int32?
    private var timedOut = false
    private var completed = false
    private var cancelled = false
    private var launched: Process?

    init(scheduler: LeoProcessScheduler) {
        self.scheduler = scheduler
    }

    func begin(_ continuation: CheckedContinuation<LeoProcessResult, Error>) {
        lock.withLock { self.continuation = continuation }
    }

    /// Under the lock, so a cancel lands either before (nothing is launched)
    /// or after (the child is terminated).
    func launch(_ process: Process) throws {
        try lock.withLock {
            guard !cancelled else { throw CancellationError() }
            try process.run()
            launched = process
        }
    }

    /// Terminates the child, escalating like a timeout. The call then ends as
    /// soon as the child has exited, without waiting on its pipes.
    func cancel() {
        let running = lock.withLock { () -> Process? in
            guard !completed, !cancelled else { return nil }
            cancelled = true
            return launched
        }
        guard let running else { return }
        running.terminate()
        escalateAfterGracePeriod(process: running)
        lock.withLock { completeIfReady() }
    }

    func startTimeout(after timeout: TimeInterval, process: Process) {
        scheduler.after(timeout) { [weak self, weak process] in
            guard let self else { return }
            self.lock.lock()
            guard !self.completed else { self.lock.unlock(); return }
            self.timedOut = true
            self.lock.unlock()
            process?.terminate()
            self.escalateAfterGracePeriod(process: process)
        }
    }

    private func escalateAfterGracePeriod(process: Process?) {
        scheduler.after(1) { [weak self, weak process] in
            guard let self else { return }
            self.lock.lock()
            let stillRunning = !self.completed
            self.lock.unlock()
            guard stillRunning else { return }
            if let process, process.isRunning {
                Darwin.kill(process.processIdentifier, SIGKILL)
            }
            self.scheduler.after(1) { [weak self] in
                self?.forceComplete()
            }
        }
    }

    func read(_ handle: FileHandle, isStandardOutput: Bool) {
        let data = handle.readDataToEndOfFile()
        lock.lock()
        if isStandardOutput { stdout = data } else { stderr = data }
        readersRemaining -= 1
        completeIfReady()
        lock.unlock()
    }

    func finished(status: Int32) {
        lock.lock()
        self.status = status
        completeIfReady()
        lock.unlock()
    }

    func failed(_ error: Error) {
        lock.withLock { complete(.failure(error)) }
    }

    /// Forces completion (as `.timeout`, or cancelled) once the post-SIGKILL drain
    /// grace period has elapsed, regardless of whether the pipe readers
    /// have reached EOF -- a lingering grandchild holding a pipe open must
    /// never hang the caller forever.
    private func forceComplete() {
        lock.withLock { complete(.failure(cancelled ? CancellationError() : LeoDaemonError.timeout)) }
    }

    /// Called with the lock held.
    private func completeIfReady() {
        guard let status, cancelled || readersRemaining == 0 else { return }
        if cancelled { return complete(.failure(CancellationError())) }
        complete(timedOut
            ? .failure(LeoDaemonError.timeout)
            : .success(LeoProcessResult(stdout: stdout, stderr: stderr, status: status)))
    }

    /// Called with the lock held. Only the first completion counts.
    private func complete(_ result: Result<LeoProcessResult, Error>) {
        guard !completed else { return }
        completed = true
        launched = nil
        continuation?.resume(with: result)
    }
}
