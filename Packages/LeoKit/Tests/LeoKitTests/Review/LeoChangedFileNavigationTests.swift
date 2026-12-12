import Foundation
import Testing

@testable import LeoKit

struct LeoChangedFileNavigationTests {
    private func nav(_ paths: [String], current: String?) -> LeoChangedFileNavigation {
        LeoChangedFileNavigation(paths: paths, current: current)
    }

    @Test func middleFileHasBothNeighboursInOrder() {
        let n = nav(["a", "b", "c"], current: "b")
        #expect(n.index == 1)
        #expect(n.previous == "a")
        #expect(n.next == "c")
    }

    @Test func theEndsDoNotWrap() {
        #expect(nav(["a", "b", "c"], current: "a").previous == nil)
        #expect(nav(["a", "b", "c"], current: "a").next == "b")
        #expect(nav(["a", "b", "c"], current: "c").next == nil)
        #expect(nav(["a", "b", "c"], current: "c").previous == "b")
    }

    @Test func oneFileHasNoNeighbours() {
        let n = nav(["only"], current: "only")
        #expect(n.previous == nil)
        #expect(n.next == nil)
        #expect(!n.isEmpty)
    }

    @Test func zeroFilesIsEmptyWithNoNeighbours() {
        let n = nav([], current: nil)
        #expect(n.isEmpty)
        #expect(n.previous == nil)
        #expect(n.next == nil)
        #expect(n.index == nil)
    }

    @Test func noCurrentFileStartsAtTheFirst() {
        let n = nav(["a", "b"], current: nil)
        #expect(n.index == nil)
        #expect(n.next == "a")
        #expect(n.previous == nil)
    }

    @Test func aCurrentFileNotInTheListStartsAtTheFirst() {
        let n = nav(["a", "b"], current: "gone")
        #expect(n.index == nil)
        #expect(n.next == "a")
        #expect(n.previous == nil)
    }

    private func files(_ paths: [String]) -> [LeoChangedFile] {
        paths.map { LeoChangeSetTests.file($0, add: 1, del: 0) }
    }

    @Test func filterIsCaseInsensitiveAndKeepsOrder() {
        let all = files(["src/Zed.swift", "src/alpha.swift", "docs/ZED.md"])
        #expect(LeoChangedFileNavigation.filter(all, query: "zed").map(\.path) == ["src/Zed.swift", "docs/ZED.md"])
    }

    @Test func filterNeedsEveryToken() {
        let all = files(["leo/changes/Model.swift", "leo/editor/Model.swift", "other/changes.swift"])
        #expect(LeoChangedFileNavigation.filter(all, query: "leo model").map(\.path) == ["leo/changes/Model.swift", "leo/editor/Model.swift"])
        #expect(LeoChangedFileNavigation.filter(all, query: "  changes   leo ").map(\.path) == ["leo/changes/Model.swift"])
        #expect(LeoChangedFileNavigation.filter(all, query: "nope").isEmpty)
    }

    @Test func emptyOrBlankQueryReturnsEverything() {
        let all = files(["a", "b"])
        #expect(LeoChangedFileNavigation.filter(all, query: "").map(\.path) == ["a", "b"])
        #expect(LeoChangedFileNavigation.filter(all, query: "   ").map(\.path) == ["a", "b"])
    }

    @Test func aThousandPathsStayCorrect() {
        let paths = (0..<1000).map { "dir\($0 % 10)/file\($0).swift" }
        let n = nav(paths, current: "dir5/file505.swift")
        #expect(n.index == 505)
        #expect(n.previous == "dir4/file504.swift")
        #expect(n.next == "dir6/file506.swift")
        let hits = LeoChangedFileNavigation.filter(files(paths), query: "dir3 file9")
        #expect(hits.count == 11)
        #expect(hits.allSatisfy { $0.path.hasPrefix("dir3/file9") })
    }
}
