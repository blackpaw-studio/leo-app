import Testing

@testable import Ghostty

@MainActor
struct LeoSetupDecisionCacheTests {
    private final class Source {
        var answers: [Bool?]
        private(set) var calls = 0
        init(_ answers: [Bool?]) { self.answers = answers }
        func next() -> Bool? {
            calls += 1
            return answers.isEmpty ? nil : answers.removeFirst()
        }
    }

    @Test func aFailedLoadIsNotCachedSoTheNextAskRetries() async {
        let source = Source([nil, true])
        let cache = LeoSetupDecisionCache()
        #expect(await cache.decide { source.next() } == nil)
        #expect(cache.needsRetry)
        #expect(await cache.decide { source.next() } == true)
        #expect(!cache.needsRetry)
        #expect(source.calls == 2)
    }

    @Test func anAnswerIsCachedForTheEpisode() async {
        let source = Source([false, true])
        let cache = LeoSetupDecisionCache()
        #expect(await cache.decide { source.next() } == false)
        #expect(await cache.decide { source.next() } == false)
        #expect(source.calls == 1)
    }

    @Test func resetStartsANewEpisode() async {
        let source = Source([false, true])
        let cache = LeoSetupDecisionCache()
        _ = await cache.decide { source.next() }
        cache.reset()
        #expect(await cache.decide { source.next() } == true)
    }

    @Test func askersDuringALoadShareIt() async {
        let source = Source([true])
        let cache = LeoSetupDecisionCache()
        async let first = cache.decide { await Task.yield(); return source.next() }
        async let second = cache.decide { source.next() }
        #expect(await (first, second) == (true, true))
        #expect(source.calls == 1)
    }
}
