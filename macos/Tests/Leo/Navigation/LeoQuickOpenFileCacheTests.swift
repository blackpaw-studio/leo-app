import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoQuickOpenFileCacheTests {
    private struct Boom: Error {}

    @MainActor private final class Source {
        var paths = ["a.swift", "b.swift"]
        var fails = false
        var loads = 0

        func load() throws -> LeoLoadedFileList {
            loads += 1
            if fails { throw Boom() }
            return LeoLoadedFileList(list: LeoFileList(paths: paths, isTruncated: false), origin: .git)
        }
    }

    @Test
    func refreshFailureKeepsTheCachedListAndSaysWhy() async {
        let source = Source()
        let cache = LeoQuickOpenFileCache(load: { try source.load() })
        await cache.refresh()
        source.fails = true

        await cache.refresh()

        #expect(cache.loaded?.paths == ["a.swift", "b.swift"])
        #expect(cache.lastError != nil)
        source.fails = false
        await cache.refresh()
        #expect(cache.lastError == nil)
    }

    @Test
    func dropRemovesAPathUntilTheNextRefresh() async {
        let source = Source()
        let cache = LeoQuickOpenFileCache(load: { try source.load() })
        await cache.refresh()

        cache.drop(path: "a.swift")
        #expect(cache.loaded?.paths == ["b.swift"])

        await cache.refresh()
        #expect(cache.loaded?.paths == ["a.swift", "b.swift"])
    }

    @Test
    func theFirstBadgesSeenAreTheBaselineNotAChange() async {
        let source = Source()
        let cache = LeoQuickOpenFileCache(load: { try source.load() })

        await cache.noteBadges(["/w/new.swift": .untracked])

        #expect(source.loads == 0)
    }

    @Test
    func anUnchangedListIsNotPublishedAgain() async {
        let source = Source()
        let cache = LeoQuickOpenFileCache(load: { try source.load() })
        var published = 0
        let subscription = cache.$loaded.sink { _ in published += 1 }
        await cache.refresh()
        let afterFirst = published

        await cache.refresh()
        #expect(published == afterFirst, "a refresh that found the same files changes nothing")

        source.paths.append("c.swift")
        await cache.refresh()
        #expect(published == afterFirst + 1)
        subscription.cancel()
    }
}
