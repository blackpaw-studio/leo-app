import Foundation

/// One event of a streamed command: stdout as it arrives, then exactly one `.exit`.
public enum LeoCommandOutput: Sendable, Equatable {
    case stdout(Data)
    /// The last event: the exit status and the stderr the runner kept.
    case exit(status: Int32, stderr: String)
}

/// A streamed command. It yields `.stdout` chunks in order and one `.exit`, then finishes, or
/// it finishes throwing a `LeoCommandError` (with the same mapping a buffered `run` uses).
public typealias LeoCommandStream = AsyncThrowingStream<LeoCommandOutput, any Error>

/// A runner that hands stdout over while the command runs, so a caller can stop at its own cap
/// instead of failing at `outputLimit`, which streams ignore.
///
/// Ending consumption early stops the command: cancelling the consuming task, or dropping the
/// stream and its iterator, terminates the stream, and a process-backed runner then kills the
/// command's whole process group.
public protocol LeoStreamingCommandRunner: LeoCommandRunner {
    func stream(_ command: LeoCommand) -> LeoCommandStream
}

extension LeoCommandRunner {
    /// `command` as a stream: through `stream(_:)` when this runner streams, otherwise by running
    /// it buffered and yielding its whole stdout once (still subject to `outputLimit`).
    public func outputStream(_ command: LeoCommand) -> LeoCommandStream {
        if let streaming = self as? any LeoStreamingCommandRunner { return streaming.stream(command) }
        return .producing { continuation in
            do throws(LeoCommandError) {
                let result = try await run(command)
                if !result.stdout.isEmpty { continuation.yield(.stdout(result.stdout)) }
                continuation.yield(.exit(status: result.status, stderr: result.stderr))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }
}

extension AsyncThrowingStream where Failure == any Error {
    /// A stream fed by `body` in its own task. Terminating the stream early (the consumer is
    /// cancelled or lets go of it) cancels that task, so whatever `body` awaits is cancelled too.
    public static func producing(_ body: @escaping @Sendable (Continuation) async -> Void) -> Self {
        Self { continuation in
            let task = Task { await body(continuation) }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// A stream that fails at once, for a command refused before anything ran.
    public static func failed(_ error: any Error) -> Self {
        Self { $0.finish(throwing: error) }
    }
}
