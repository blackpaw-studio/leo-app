import Foundation

/// A FIFO counting semaphore for one host. At most `permits` commands run at once,
/// so a search can never starve status polling. Waiters can be cancelled without
/// leaking a permit.
public actor LeoCommandLimiter {
    public static let defaultPermits = 4

    private struct Waiter {
        let id: UInt64
        let continuation: CheckedContinuation<Bool, Never>
    }

    public let permits: Int
    private var available: Int
    private var waiters: [Waiter] = []
    private var nextID: UInt64 = 0
    private var queueWatchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    public init(permits: Int = LeoCommandLimiter.defaultPermits) {
        precondition(permits > 0)
        self.permits = permits
        self.available = permits
    }

    /// Takes a permit, queueing behind earlier callers. Throws `.cancelled` when the
    /// calling task is cancelled before a permit is granted.
    public func acquire() async throws(LeoCommandError) {
        if Task.isCancelled { throw .cancelled }
        if available > 0 {
            available -= 1
            return
        }
        let id = nextID
        nextID += 1
        let granted = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                waiters.append(Waiter(id: id, continuation: continuation))
                notifyQueueWatchers()
                // Cancellation may have fired before the waiter was registered.
                if Task.isCancelled { cancelWaiter(id: id) }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: id) }
        }
        if !granted { throw .cancelled }
    }

    /// Returns a permit, handing it straight to the oldest waiter if there is one.
    public func release() {
        if waiters.isEmpty {
            available = min(available + 1, permits)
        } else {
            waiters.removeFirst().continuation.resume(returning: true)
        }
    }

    private func cancelWaiter(id: UInt64) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(returning: false)
    }

    private func notifyQueueWatchers() {
        let ready = queueWatchers.filter { waiters.count >= $0.count }
        queueWatchers.removeAll { waiters.count >= $0.count }
        for watcher in ready { watcher.continuation.resume() }
    }

    /// Suspends until at least `count` callers are queued. Lets tests enqueue
    /// waiters in a known order without sleeping.
    func waitUntilQueued(_ count: Int) async {
        if waiters.count >= count { return }
        await withCheckedContinuation { queueWatchers.append((count, $0)) }
    }
}
