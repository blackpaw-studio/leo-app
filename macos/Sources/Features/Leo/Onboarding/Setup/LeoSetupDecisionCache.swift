import Foundation

/// One trigger answer per live-daemon episode, shared by the setup trigger and
/// the Claude offer. A failed load (nil) is never remembered: the next ask
/// looks again, and `needsRetry` tells the caller to ask on the next snapshot.
@MainActor final class LeoSetupDecisionCache {
    private var task: Task<Bool?, Never>?
    private(set) var needsRetry = false

    func decide(_ evaluate: @escaping @MainActor () async -> Bool?) async -> Bool? {
        if let task { return await task.value }
        let fresh = Task { @MainActor in await evaluate() }
        task = fresh
        let answer = await fresh.value
        needsRetry = answer == nil
        if answer == nil, task == fresh { task = nil }
        return answer
    }

    /// The daemon went away: the next episode starts clean.
    func reset() {
        task = nil
        needsRetry = false
    }
}
