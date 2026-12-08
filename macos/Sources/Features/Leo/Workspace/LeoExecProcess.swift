import Darwin
import Foundation
import LeoKit

/// The single process driver both command runners use. It launches one executable, feeds it
/// `stdin` (or `/dev/null`), reads stdout and stderr concurrently, and enforces what a
/// `LeoCommand` promises:
///
/// - the child leads its own process group, and every signal goes to the whole group, so a
///   hook or filter it started cannot outlive a timeout or cancel;
/// - stdout past `outputLimit` kills the group and fails as `.outputTooLarge` (a buffered run;
///   `stream` hands stdout over as it arrives instead, and the caller stops it);
/// - at the timeout it sends SIGTERM, then SIGKILL after one second, then stops waiting one
///   second later, all through `LeoProcessScheduler` so tests step it by hand;
/// - cancelling the calling task fails as `.cancelled` at once and kills the group; for a
///   stream, so does ending the stream early (cancelling its consumer, or letting go of it);
/// - on every way of finishing the pipe readers end and their descriptors close, even when a
///   process that left the group still holds the other end.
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
        /// With no `stdin` data: give the child a stdin pipe and hold it open, writing nothing,
        /// until the run ends. ssh then keeps the remote command's stdin open while it runs, and
        /// the remote side sees EOF when this end goes away.
        var keepsStdinOpen = false
    }

    func run(_ request: Request) async throws(LeoCommandError) -> LeoCommandResult {
        let run = LeoExecRun(scheduler: scheduler, output: .buffered(limit: request.outputLimit))
        onRunCreated?(run)
        let outcome: Result<LeoCommandResult, LeoCommandError> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                run.start(request) { continuation.resume(returning: $0) }
            }
        } onCancel: {
            run.cancel()
        }
        return try outcome.get()
    }

    /// The same run, with stdout handed over chunk by chunk as it is read. `request.outputLimit`
    /// does not apply: the consumer stops when it has enough, and stdout past `ceiling` kills the
    /// group and ends the stream with `.outputTooLarge`, bounding a consumer that never stops.
    /// The stream ends with `.exit` (its `stdout` stays empty) or throws what `run` would.
    /// Ending it early (the consumer is cancelled or lets go) cancels the run, which kills the
    /// group exactly as a cancelled `run` does.
    func stream(_ request: Request, ceiling: Int = LeoCommandOutputLimit.stream) -> LeoCommandStream {
        LeoCommandStream { continuation in
            let run = LeoExecRun(scheduler: scheduler, output: .streamed(limit: ceiling) { continuation.yield(.stdout($0)) })
            onRunCreated?(run)
            // Set before the launch, so an end that comes first still reaches the run.
            continuation.onTermination = { termination in
                if case .cancelled = termination { run.cancel() }
            }
            run.start(request) { outcome in
                switch outcome {
                case .success(let result):
                    continuation.yield(.exit(status: result.status, stderr: result.stderr))
                    continuation.finish()
                case .failure(let error):
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

extension Duration {
    var seconds: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}

/// Where a run's stdout goes.
private enum LeoExecOutput {
    /// Kept for the result, failing the run as `.outputTooLarge` past `limit`.
    case buffered(limit: Int)
    /// Handed over chunk by chunk, in order, on the run's queue, failing the run as
    /// `.outputTooLarge` once more than `limit` bytes have come.
    case streamed(limit: Int, @Sendable (Data) -> Void)
}

/// One run's state. Every field but `readBuffer` is guarded by `lock`; the completion is called
/// exactly once. The dispatch sources run on `queue`, which owns `readBuffer`.
private final class LeoExecRun: @unchecked Sendable {
    typealias Completion = @Sendable (Result<LeoCommandResult, LeoCommandError>) -> Void

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "studio.blackpaw.leo.exec", qos: .userInitiated)
    private let scheduler: LeoProcessScheduler
    private let outputLimit: Int
    /// The streamed output's receiver, dropped when the run ends so nothing reaches it later
    /// (and so it no longer holds the stream that holds this run).
    private var onOutput: (@Sendable (Data) -> Void)?
    private let finished = DispatchSemaphore(value: 0)
    private var readBuffer = [UInt8](repeating: 0, count: 64 * 1024)
    private var completion: Completion?
    /// Stdout bytes read so far in streamed mode.
    private var streamedBytes = 0
    /// The stdin pipe held open for `keepsStdinOpen`, closed when the run ends.
    private var heldStdin: Int32?
    private var sources: [any DispatchSourceProtocol] = []
    /// The child's pid, which is its process group id, until the leader has been reaped. The
    /// leader stays unreaped until the run is over, so the id cannot be reused while a signal
    /// might still go to it.
    private var processGroup: pid_t?
    private var stdout = Data()
    private var stderr = Data()
    private var readersRemaining = 2
    private var exitStatus: Int32?
    private var timedOut = false
    private var cancelRequested = false
    private var completed = false
    private var endedAbnormally = false

    init(scheduler: LeoProcessScheduler, output: LeoExecOutput) {
        self.scheduler = scheduler
        switch output {
        case .buffered(let limit):
            outputLimit = limit
        case .streamed(let limit, let receiver):
            outputLimit = limit
            onOutput = receiver
        }
    }

    // MARK: Start

    func start(_ launch: LeoExecProcess.Request, completion: @escaping Completion) {
        lock.lock()
        if cancelRequested {
            completed = true
            onOutput = nil
            lock.unlock()
            completion(.failure(.cancelled))
            return
        }
        self.completion = completion
        lock.unlock()

        let child: LeoSpawnedProcess
        do throws(LeoSpawnError) {
            child = try LeoPosixSpawn.launch(
                executable: launch.executable, arguments: launch.arguments, directory: launch.directory,
                environment: launch.environment, hasStdin: launch.stdin != nil || launch.keepsStdinOpen)
        } catch {
            complete(.failure(.launchFailed(error.message)))
            return
        }
        lock.lock()
        processGroup = child.pid
        let alreadyDone = completed  // cancelled while launching
        lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in reap(child.pid) }
        if alreadyDone {
            signalGroup(SIGKILL)
            for descriptor in [child.stdout, child.stderr] + (child.stdin.map { [$0] } ?? []) { _ = close(descriptor) }
            return
        }

        scheduler.after(launch.timeout.seconds) { [weak self] in self?.timeoutFired() }
        startReader(child.stdout, isOutput: true)
        startReader(child.stderr, isOutput: false)
        if let descriptor = child.stdin, let data = launch.stdin {
            startWriter(descriptor, data: data)
        } else if let descriptor = child.stdin {
            hold(descriptor)
        }
    }

    // MARK: Pipes

    /// Reads until EOF through a dispatch source, so ending the run can cancel it (which closes
    /// the descriptor) instead of leaving a thread blocked in `read`.
    private func startReader(_ descriptor: Int32, isOutput: Bool) {
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [self] in drain(descriptor, from: source, isOutput: isOutput) }
        source.setCancelHandler { _ = close(descriptor) }
        register(source)
    }

    private func drain(_ descriptor: Int32, from source: any DispatchSourceProtocol, isOutput: Bool) {
        let count = read(descriptor, &readBuffer, readBuffer.count)
        if count < 0, errno == EAGAIN || errno == EINTR { return }
        guard count > 0 else {
            source.cancel()
            readerFinished()
            return
        }
        lock.lock()
        guard !completed else { lock.unlock(); return }
        if isOutput, let onOutput {
            streamedBytes += count
            let exceeded = streamedBytes > outputLimit
            lock.unlock()
            guard !exceeded else {
                complete(.failure(.outputTooLarge))
                signalGroup(SIGKILL)
                return
            }
            // On the run's serial queue, so chunks arrive in order and all before the exit.
            onOutput(Data(readBuffer[..<count]))
            return
        }
        if isOutput {
            stdout.append(contentsOf: readBuffer[..<count])
        } else if stderr.count < LeoExecProcess.stderrLimit {
            stderr.append(contentsOf: readBuffer[..<min(count, LeoExecProcess.stderrLimit - stderr.count)])
        }
        let exceeded = isOutput && stdout.count > outputLimit
        lock.unlock()
        if exceeded {
            complete(.failure(.outputTooLarge))
            signalGroup(SIGKILL)
        }
    }

    /// Writes stdin in chunks as the pipe accepts them, then closes it. EPIPE (the tool quit
    /// without reading it all) ends the writing too.
    private func startWriter(_ descriptor: Int32, data: Data) {
        guard !data.isEmpty else {
            _ = close(descriptor)
            return
        }
        let source = DispatchSource.makeWriteSource(fileDescriptor: descriptor, queue: queue)
        let cursor = LeoWriteCursor()
        source.setEventHandler {
            let remaining = data.count - cursor.offset
            let written = data.withUnsafeBytes { write(descriptor, $0.baseAddress! + cursor.offset, min(remaining, 64 * 1024)) }
            if written < 0, errno == EAGAIN || errno == EINTR { return }
            if written > 0 { cursor.offset += written }
            if written <= 0 || cursor.offset >= data.count { source.cancel() }
        }
        source.setCancelHandler { _ = close(descriptor) }
        register(source)
    }

    /// Keeps the stdin pipe open, writing nothing, until the run ends (or closes it now if it has).
    private func hold(_ descriptor: Int32) {
        lock.lock()
        let ended = completed
        if !ended { heldStdin = descriptor }
        lock.unlock()
        if ended { _ = close(descriptor) }
    }

    /// Starts `source`, unless the run already ended: then it is cancelled, which closes its descriptor.
    private func register(_ source: any DispatchSourceProtocol) {
        lock.lock()
        let ended = completed
        if !ended { sources.append(source) }
        lock.unlock()
        source.activate()
        if ended { source.cancel() }
    }

    private func readerFinished() {
        lock.lock()
        readersRemaining -= 1
        let result = readyResult()
        lock.unlock()
        if let result { complete(result) }
    }

    // MARK: Exit

    /// Waits for the leader to exit without reaping it, reports the exit, then waits for the run
    /// to be over: a run that ended badly gets a last SIGKILL to the group (stragglers the leader
    /// left behind), and only then is the leader reaped and the group id released.
    private func reap(_ pid: pid_t) {
        var info = siginfo_t()
        while waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT) < 0 && errno == EINTR {}
        let status = info.si_status
        lock.lock()
        exitStatus = status
        let result = readyResult()
        lock.unlock()
        if let result { complete(result) }

        finished.wait()
        lock.lock()
        if endedAbnormally { _ = killpg(pid, SIGKILL) }
        processGroup = nil
        lock.unlock()
        var raw: Int32 = 0
        while waitpid(pid, &raw, 0) < 0 && errno == EINTR {}
    }

    /// The outcome once the process has exited and both pipes hit EOF. Lock held.
    private func readyResult() -> Result<LeoCommandResult, LeoCommandError>? {
        guard !completed, readersRemaining == 0, let exitStatus else { return nil }
        if timedOut { return .failure(.timedOut) }
        let text = String(data: stderr, encoding: .utf8) ?? String(data: stderr, encoding: .isoLatin1) ?? ""
        return .success(LeoCommandResult(status: exitStatus, stdout: stdout, stderr: text))
    }

    // MARK: Ending

    /// Reports the outcome once, ends every reader and the writer (closing their descriptors, whoever
    /// still holds the other ends), and lets the reaper finish.
    private func complete(_ result: Result<LeoCommandResult, LeoCommandError>) {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        completed = true
        if case .failure = result { endedAbnormally = true }
        let completion = self.completion
        self.completion = nil
        onOutput = nil
        let stdinToClose = heldStdin
        heldStdin = nil
        let ending = sources
        sources = []
        stdout = Data()
        stderr = Data()
        lock.unlock()
        ending.forEach { $0.cancel() }
        if let stdinToClose { _ = close(stdinToClose) }
        finished.signal()
        completion?(result)
    }

    private func timeoutFired() {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        timedOut = true
        lock.unlock()
        terminateGroup()
        // A process that left the group and holds a pipe open must not hang the caller: stop
        // waiting once the SIGKILL grace has also passed.
        scheduler.after(LeoExecProcess.killGrace * 2) { [weak self] in self?.complete(.failure(.timedOut)) }
    }

    func cancel() {
        lock.lock()
        cancelRequested = true
        lock.unlock()
        complete(.failure(.cancelled))
        terminateGroup()
    }

    /// SIGTERM to the group now, SIGKILL after the grace period. Nothing to do before the launch
    /// (`start` kills a child that was cancelled while launching) or after the reap.
    private func terminateGroup() {
        lock.lock()
        let hasGroup = processGroup != nil
        lock.unlock()
        guard hasGroup else { return }
        signalGroup(SIGTERM)
        scheduler.after(LeoExecProcess.killGrace) { [weak self] in self?.signalGroup(SIGKILL) }
    }

    /// Signals the whole group while its leader is unreaped, so the id still names it.
    private func signalGroup(_ signal: Int32) {
        lock.lock()
        defer { lock.unlock() }
        if let processGroup { _ = killpg(processGroup, signal) }
    }
}

/// How much of stdin has been written; only touched on the run's dispatch queue.
private final class LeoWriteCursor: @unchecked Sendable {
    var offset = 0
}
