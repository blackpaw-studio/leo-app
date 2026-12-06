import Foundation
import Testing

@testable import LeoKit

struct LeoChangeSetTests {
    static func file(_ path: String, add: Int?, del: Int?, state: LeoChangedFile.LoadState = .loaded) -> LeoChangedFile {
        LeoChangedFile(
            diff: LeoFileDiff(
                path: path, oldPath: nil, status: .modified, similarity: nil, oldMode: nil, newMode: nil,
                isBinary: false, isSubmodule: false, hunks: [], isValidUTF8: true, oldBlob: nil, newBlob: nil),
            state: state, additions: add, deletions: del)
    }

    @Test func totalsSumListedCountsAndSkipUnknownOnes() {
        let totals = LeoChangeTotals(files: [
            Self.file("a", add: 3, del: 1), Self.file("b", add: 10, del: 0), Self.file("bin", add: nil, del: nil),
        ])
        #expect(totals == LeoChangeTotals(fileCount: 3, additions: 13, deletions: 1))
    }

    @Test func versionsFetchEachBlobOnceAndOnlyWhenAsked() async throws {
        let counter = LeoFetchCounter()
        let versions = LeoFileVersions(
            mergeBase: { await counter.hit("mb"); return Data("base".utf8) },
            head: { await counter.hit("head"); return nil },
            index: { await counter.hit("index"); return Data([0xff, 0xfe]) })
        #expect(await counter.hits.isEmpty)
        #expect(try await versions.mergeBase() == .text("base"))
        #expect(try await versions.mergeBase() == .text("base"))
        #expect(try await versions.head() == .absent)
        #expect(try await versions.index() == .undecodable)
        #expect(await counter.hits == ["mb": 1, "head": 1, "index": 1])
    }

    @Test func aThrowingLoaderIsRetriedNotCached() async throws {
        struct Boom: Error {}
        let counter = LeoFetchCounter()
        let versions = LeoFileVersions(
            mergeBase: {
                await counter.hit("mb")
                if await counter.hits["mb"] == 1 { throw Boom() }
                return Data("ok".utf8)
            },
            head: { nil }, index: { nil })
        await #expect(throws: Boom.self) { try await versions.mergeBase() }
        #expect(try await versions.mergeBase() == .text("ok"))
    }
}

actor LeoFetchCounter {
    private(set) var hits: [String: Int] = [:]
    func hit(_ key: String) { hits[key, default: 0] += 1 }
}
