import Darwin
import Foundation
import LeoKit

/// The single process driver both command runners use. It launches one executable, feeds it
/// `stdin` (or `/dev/null`), reads stdout and stderr concurrently, and enforces what a
/// `LeoCommand` promises:
///
/// - stdout past `outputLimit` kills the process and fails as `.outputTooLarge`;
/// - at the timeout it sends SIGTERM, then SIGKILL after one second, then stops waiting one
///   second later, all through `LeoProcessScheduler` so tests step it by hand;
/// - cancelling the calling task fails as `.cancelled` at once and kills the process.
///
/// `LeoProcessRunner` stays as it is: it has no stdin, working directory, output limit or
/// cancellation, and other callers depend on it.
struct LeoExecProcess: Sendable {
    /// How much stderr is kept; the rest is drained and dropped.
    static let stderrLimit = 1 << 20
    /// Grace between SIGTERM and SIGKILL, and between SIGKILL and giving up on the pipes.
    static let killGrace: TimeInterval = 1

    let scheduler: LeoProcessScheduler
    /// Test seam: called with each run as it is created, so a test can watch it deallocate.
    let onRunCreated: (@Sendable (AnyObject) -> Void)?

    init(scheduler: LeoProcessScheduler = .dispatch, onRunCreated: (@Sendable (AnyObject) -> Void)? = nil) {
        self.scheduler = scheduler
        self.onRunCreated = onRunCreated
    }

    /// What to launch and the limits to enforce.
    struct Request: Sendable {
        let executable: URL
        let arguments: [String]
        let directory: String?
        /// The child's whole environment; nil inherits the app's.
        let environment: [String: String]?
        let stdin: Data?
        let timeout: Duration
        let outputLimit: Int
    }

    func run(_ request: Request) async throws(LeoCommandError) -> LeoCommandResult {
        let run = LeoExecRun(scheduler: scheduler, outputLimit: request.outputLimit)
        onRunCreated?(run)
        let outcome: Result<LeoCommandResult, LeoCommandError> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in run.start(request, continuation: continuation) }
        } onCancel: {
            run.cancel()
        }
        return try outcome.get()
    }
}

extension Duration {
    var seconds: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}

/// One run's state. Every field is guarded by `lock`; the continuation resumes exactly once.
private final class LeoExecRun: @unchecked Sendable {
    private let lock = NSLock()
    private let scheduler: LeoProcessScheduler
    private let outputLimit: Int
    private var continuation: CheckedContinuation<Result<LeoCommandResult, LeoCommandError>, Never>?
    private var process: Process?
    private var stdout = Data()
    private var stderr = Data()
    private var readersRemaining = 2
    private var status: Int32?
    private var timedOut = false
    private var cancelRequested = false
    private var completed = false

    init(scheduler: LeoProcessScheduler, outputLimit: Int) {
        self.scheduler = scheduler
        self.outputLimit = outputLimit
    }

    // MARK: Start

    func start(_ launch: LeoExecProcess.Request, continuation: CheckedContinuation<Result<LeoCommandResult, LeoCommandError>, Never>) {
        lock.lock()
        if cancelRequested {
            completed = true
            lock.unlock()
            continuation.resume(returning: .failure(.cancelled))
            return
        }
        self.continuation = continuation
        lock.unlock()

        let process = Process()
        process.executableURL = launch.executable
        process.arguments = launch.arguments
        if let directory = launch.directory { process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true) }
        if let environment = launch.environment { process.environment = environment }
        let stdout = Pipe()
        let stderr = Pipe()
        let stdin = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = launch.stdin == nil ? FileHandle.nullDevice : stdin
        process.terminationHandler = { [self] process in exited(status: process.terminationStatus) }

        do { try process.run() } catch {
            complete(.failure(.launchFailed("cannot run \(launch.executable.lastPathComponent): \(error.localizedDescription)")))
            return
        }
        lock.lock()
        self.process = process
        let alreadyDone = completed  // cancelled while launching
        lock.unlock()
        if alreadyDone {
            terminate(process)
            return
        }

        // Weak: the pending deadline must not keep a finished run (and its output buffers) alive.
        scheduler.after(launch.timeout.seconds) { [weak self] in self?.timeoutFired() }
        if let data = launch.stdin { writeAndClose(data, to: stdin.fileHandleForWriting) }
        DispatchQueue.global(qos: .userInitiated).async { [self] in readOutput(stdout.fileHandleForReading) }
        DispatchQueue.global(qos: .userInitiated).async { [self] in readErrors(stderr.fileHandleForReading) }
    }

    /// Writes on a background queue. A tool that exits before reading all of stdin must not
    /// kill the app with SIGPIPE, so the descriptor opts out of the signal.
    private func writeAndClose(_ data: Data, to handle: FileHandle) {
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        DispatchQueue.global(qos: .userInitiated).async {
            try? handle.write(contentsOf: data)
            try? handle.close()
        }
    }

    // MARK: Reading

    private func readOutput(_ handle: FileHandle) {
        while let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
            lock.lock()
            guard !completed else { lock.unlock(); break }
            stdout.append(chunk)
            let exceeded = stdout.count > outputLimit
            lock.unlock()
            if exceeded {
                complete(.failure(.outputTooLarge))
                killProcess()
                break
            }
        }
        readerFinished()
    }

    private func readErrors(_ handle: FileHandle) {
        while let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
            lock.lock()
            if stderr.count < LeoExecProcess.stderrLimit {
                stderr.append(chunk.prefix(LeoExecProcess.stderrLimit - stderr.count))
            }
            lock.unlock()
        }
        readerFinished()
    }

    private func readerFinished() {
        lock.lock()
        readersRemaining -= 1
        let result = readyResult()
        lock.unlock()
        if let result { complete(result) }
    }

    private func exited(status: Int32) {
        lock.lock()
        self.status = status
        let result = readyResult()
        lock.unlock()
        if let result { complete(result) }
    }

    /// The outcome once the process has exited and both pipes hit EOF. Lock held.
    private func readyResult() -> Result<LeoCommandResult, LeoCommandError>? {
        guard !completed, readersRemaining == 0, let status else { return nil }
        if timedOut { return .failure(.timedOut) }
        return .success(LeoCommandResult(status: status, stdout: stdout, stderr: String(data: stderr, encoding: .utf8) ?? String(data: stderr, encoding: .isoLatin1) ?? ""))
    }

    // MARK: Ending

    private func complete(_ result: Result<LeoCommandResult, LeoCommandError>) {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        completed = true
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: result)
    }

    private func timeoutFired() {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        timedOut = true
        let process = self.process
        lock.unlock()
        if let process { terminate(process) }
        // A grandchild holding a pipe open must not hang the caller: stop waiting after the
        // SIGKILL grace has also passed.
        scheduler.after(LeoExecProcess.killGrace * 2) { [weak self] in self?.complete(.failure(.timedOut)) }
    }

    func cancel() {
        lock.lock()
        cancelRequested = true
        let process = self.process
        lock.unlock()
        complete(.failure(.cancelled))
        if let process { terminate(process) }
    }

    private func killProcess() {
        lock.lock()
        let process = self.process
        lock.unlock()
        if let process, process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
    }

    /// SIGTERM now, SIGKILL after the grace period if it is still running.
    private func terminate(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        scheduler.after(LeoExecProcess.killGrace) { [weak process] in
            if let process, process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
        }
    }
}
