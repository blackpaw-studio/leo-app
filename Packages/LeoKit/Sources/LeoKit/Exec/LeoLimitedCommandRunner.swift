import Foundation

/// Wraps a runner so it respects a per-host limiter.
public struct LeoLimitedCommandRunner: LeoCommandRunner {
    private let inner: any LeoCommandRunner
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
}
