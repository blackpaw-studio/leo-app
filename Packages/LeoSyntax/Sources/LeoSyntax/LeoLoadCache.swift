import os

/// Values that are slow to build, built once per key. A failed build (nil)
/// is remembered too. The build runs outside the lock, so `isLoaded` (asked
/// from the main thread) never waits for one; two threads asking for the same
/// missing key at once may both build it, and the first to finish wins.
final class LeoLoadCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: [Key: Value?]())
    private let load: @Sendable (Key) -> Value?

    init(load: @escaping @Sendable (Key) -> Value?) {
        self.load = load
    }

    func value(for key: Key) -> Value? {
        if let hit = lock.withLock({ $0[key] }) { return hit }
        let loaded = load(key)
        return lock.withLock { cached in
            if let hit = cached[key] { return hit }
            cached[key] = loaded
            return loaded
        }
    }

    func isLoaded(_ key: Key) -> Bool {
        lock.withLock { $0[key] != nil }
    }
}
