import Foundation
import Testing

@testable import LeoKit

struct LeoChatAttributedTextCacheTests {
    /// Counts `build` calls per text.
    final class Builds: @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [String: Int] = [:]

        func record(_ text: String) {
            lock.lock()
            counts[text, default: 0] += 1
            lock.unlock()
        }

        func count(_ text: String) -> Int {
            lock.lock()
            defer { lock.unlock() }
            return counts[text, default: 0]
        }
    }

    static func cache(_ builds: Builds, countLimit: Int = 100, totalCostLimit: Int = 1_000_000) -> LeoChatAttributedTextCache {
        LeoChatAttributedTextCache(countLimit: countLimit, totalCostLimit: totalCostLimit) { text in
            builds.record(text)
            return AttributedString(text.uppercased())
        }
    }

    @Test func theSameTextTwiceBuildsOnce() {
        let builds = Builds()
        let cache = Self.cache(builds)
        let first = cache.attributed("hello")
        let second = cache.attributed("hello")
        #expect(String(first.characters) == "HELLO")
        #expect(first == second)
        #expect(builds.count("hello") == 1)
    }

    @Test func distinctTextsEachGetTheirOwnResult() {
        let builds = Builds()
        let cache = Self.cache(builds)
        #expect(String(cache.attributed("one").characters) == "ONE")
        #expect(String(cache.attributed("two").characters) == "TWO")
        #expect(String(cache.attributed("one").characters) == "ONE")
        #expect(builds.count("one") == 1)
        #expect(builds.count("two") == 1)
    }

    @Test func anEntryEvictedPastTheCountLimitIsRebuilt() {
        let builds = Builds()
        let cache = Self.cache(builds, countLimit: 2)
        _ = cache.attributed("first")
        for index in 0..<50 { _ = cache.attributed("filler \(index)") }
        #expect(String(cache.attributed("first").characters) == "FIRST")
        #expect(builds.count("first") == 2)
    }

    @Test func aTextOverTheCostLimitIsStillReturnedButNotKept() {
        let builds = Builds()
        let cache = Self.cache(builds, totalCostLimit: 10)
        let long = String(repeating: "x", count: 100)
        #expect(String(cache.attributed(long).characters) == long.uppercased())
        _ = cache.attributed(long)
        #expect(builds.count(long) == 2)
    }

    @Test func aCacheCanHoldANonAttributedValueAndBuildsOncePerText() {
        let builds = Builds()
        let cache = LeoChatTextCache<Int>(countLimit: 10, totalCostLimit: 1_000) { text in
            builds.record(text)
            return text.count
        }
        #expect(cache.value("four") == 4)
        #expect(cache.value("four") == 4)
        #expect(builds.count("four") == 1)
    }
}
