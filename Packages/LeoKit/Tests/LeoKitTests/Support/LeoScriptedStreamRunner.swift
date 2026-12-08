import Foundation

@testable import LeoKit

/// A scripted `LeoStreamingCommandRunner`: each command plays a list of steps, and the runner
/// records the commands it was handed and which streams the consumer ended early.
final class LeoScriptedStreamRunner: LeoStreamingCommandRunner, @unchecked Sendable {
    enum Step: Sendable {
        case chunk(Data)
        /// Holds the stream until the gate opens.
        case wait(LeoTestGate)
        case exit(Int32, stderr: String = "")
        case fail(LeoCommandError)
        /// Never ends by itself: only the consumer ending the stream stops it.
        case hang

        static func text(_ string: String) -> Step { .chunk(Data(string.utf8)) }
    }

    typealias Script = @Sendable (LeoCommand) -> [Step]

    private let lock = NSLock()
    private let script: Script
    private var recorded: [LeoCommand] = []
    private var cancelled: Set<Int> = []

    init(_ script: @escaping Script) { self.script = script }

    var commands: [LeoCommand] { lock.withLock { recorded } }

    /// Whether the consumer ended the stream of the first command matching `where` before it
    /// finished by itself.
    func wasCancelled(where matches: (LeoCommand) -> Bool) -> Bool {
        lock.withLock { recorded.indices.contains { matches(recorded[$0]) && cancelled.contains($0) } }
    }

    func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
        var stdout = Data()
        do {
            for try await event in stream(command) {
                switch event {
                case .stdout(let data): stdout.append(data)
                case .exit(let status, let stderr): return LeoCommandResult(status: status, stdout: stdout, stderr: stderr)
                }
            }
        } catch let error as LeoCommandError {
            throw error
        } catch {
            throw .launchFailed("\(error)")
        }
        throw .cancelled
    }

    func stream(_ command: LeoCommand) -> LeoCommandStream {
        let index = lock.withLock {
            recorded.append(command)
            return recorded.count - 1
        }
        let steps = script(command)
        return LeoCommandStream { continuation in
            let task = Task { await Self.play(steps, into: continuation) }
            continuation.onTermination = { [weak self] termination in
                if case .cancelled = termination { self?.markCancelled(index) }
                task.cancel()
            }
        }
    }

    private func markCancelled(_ index: Int) {
        _ = lock.withLock { cancelled.insert(index) }
    }

    private static func play(_ steps: [Step], into continuation: LeoCommandStream.Continuation) async {
        for step in steps {
            switch step {
            case .chunk(let data): continuation.yield(.stdout(data))
            case .wait(let gate): await gate.wait()
            case .exit(let status, let stderr):
                continuation.yield(.exit(status: status, stderr: stderr))
                continuation.finish()
                return
            case .fail(let error):
                continuation.finish(throwing: error)
                return
            case .hang:
                await untilCancelled()
                return
            }
        }
        continuation.finish()
    }
}

/// Suspends until the calling task is cancelled, without polling.
func untilCancelled() async {
    let waiter = LeoCancellationWaiter()
    await withTaskCancellationHandler {
        await withCheckedContinuation { waiter.park($0) }
    } onCancel: {
        waiter.resume()
    }
}

private final class LeoCancellationWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var isResumed = false

    func park(_ continuation: CheckedContinuation<Void, Never>) {
        let resumeNow = lock.withLock {
            if isResumed { return true }
            self.continuation = continuation
            return false
        }
        if resumeNow { continuation.resume() }
    }

    func resume() {
        let parked = lock.withLock {
            isResumed = true
            defer { continuation = nil }
            return continuation
        }
        parked?.resume()
    }
}
