import Dispatch
import Foundation
import Testing

@testable import LeoSyntax

@Suite("LeoLoadCache")
struct LeoLoadCacheTests {
    /// Compiling a grammar takes about a second. The main thread asks
    /// `isLoaded` while it runs and must get its answer at once.
    @Test("isLoaded answers while a load is in flight")
    func isLoadedDoesNotWaitForALoad() {
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let cache = LeoLoadCache<String, Int> { _ in
            started.signal()
            _ = release.wait(timeout: .now() + 10)
            return 1
        }
        let loader = DispatchGroup()
        DispatchQueue.global().async(group: loader) { _ = cache.value(for: "swift") }
        started.wait()

        let answered = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var loaded = true
        DispatchQueue.global().async {
            loaded = cache.isLoaded("swift")
            answered.signal()
        }
        let answeredInTime = answered.wait(timeout: .now() + 2) == .success
        release.signal()
        loader.wait()

        #expect(answeredInTime)
        #expect(!loaded)
        #expect(cache.isLoaded("swift"))
    }

    @Test("a key loads once, and a failed load stays failed")
    func loadsOnce() {
        nonisolated(unsafe) var loads = 0
        let cache = LeoLoadCache<String, Int> { key in
            loads += 1
            return key == "good" ? 7 : nil
        }

        #expect(cache.value(for: "good") == 7)
        #expect(cache.value(for: "good") == 7)
        #expect(cache.value(for: "bad") == nil)
        #expect(cache.value(for: "bad") == nil)
        #expect(loads == 2)
        #expect(cache.isLoaded("bad"))
    }
}
