import Foundation

/// Wraps a runner so it respects a per-host limiter.
public struct LeoLimitedCommandRunner: LeoStreamingCommandRunner {
    public let inner: any LeoCommandRunner
    public let limiter: LeoCommandLimiter

    public init(wrapping inner: any LeoCommandRunner, limiter: LeoCommandLimiter) {
        self.inner = inner
        self.limiter = limiter
    }

    public func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
        try await limiter.acquire()
        do {
            let result = try await inner.run(command)
            await limiter.release()
            return result
        } catch {
            await limiter.release()
            throw error
        }
    }

    /// Takes a permit before the command starts and keeps it until the stream ends, however it
    /// ends: the last event, an error, the consumer cancelling or letting go. The permit is back
    /// before the stream finishes, so a consumer that saw the end can count on it.
    public func stream(_ command: LeoCommand) -> LeoCommandStream {
        .producing { [inner, limiter] continuation in
            do throws(LeoCommandError) {
                try await limiter.acquire()
            } catch {
                continuation.finish(throwing: error)
                return
            }
            // Ending the outer stream cancels this task, which ends the inner stream (and its
            // process) and falls through to the release.
            var failure: (any Error)?
            do {
                for try await event in inner.outputStream(command) { continuation.yield(event) }
            } catch {
                failure = error
            }
            await limiter.release()
            continuation.finish(throwing: failure)
        }
    }
}
