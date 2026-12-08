import Foundation
import Testing

@testable import LeoKit

struct LeoPathFuzzyMatcherTests {
    /// Real paths from this repo (the editor tabs family plus look-alikes).
    static let tabsFamily = [
        "macos/Sources/Features/Leo/Editor/LeoEditorTabs+Links.swift",
        "macos/Sources/Features/Leo/Editor/LeoEditorTabs.swift",
        "macos/Sources/Features/Leo/Editor/UI/LeoEditorTabBar.swift",
        "macos/Sources/Features/Leo/Editor/UI/LeoEditorTabsViewController.swift",
        "macos/Sources/Features/Leo/Integration/LeoEditorTabCommands.swift",
        "macos/Tests/Leo/Editor/LeoEditorTabBarTests.swift",
        "macos/Tests/Leo/Editor/LeoEditorTabCommandsTests.swift",
        "macos/Tests/Leo/Editor/LeoEditorTabsPinnedChangesTests.swift",
        "macos/Tests/Leo/Editor/LeoEditorTabsTests.swift",
        "macos/Tests/Leo/Editor/LeoEditorTabsViewControllerTests.swift",
        "macos/Sources/Features/Leo/Editor/LeoEditorReveal.swift",
    ]

    static func ranked(_ query: String, _ paths: [String], recents: [String] = [], limit: Int = 50) async -> [String] {
        await LeoPathFuzzyMatcher.rank(query: query, paths: paths, recents: recents, limit: limit).map(\.path)
    }

    static func score(_ query: String, _ path: String) -> Int? {
        LeoPathFuzzyMatcher.score(query: query, path: path)?.score
    }

    @Test func exactNameBeatsPrefixBeatsCamelBeatsScattered() async {
        let paths = [
            "src/stateBuffers.swift",  // scattered: t a . b . s
            "src/LeoEditorTabs.swift",  // camel hump: Tabs
            "src/tabsView.swift",  // prefix
            "src/tabs.swift",  // exact stem
        ]
        let order = await Self.ranked("tabs", paths)
        #expect(order == ["src/tabs.swift", "src/tabsView.swift", "src/LeoEditorTabs.swift", "src/stateBuffers.swift"])
    }

    /// "letabs" aligns as L-e (Leo) + T-a-b-s (the Tabs hump, one consecutive run). The
    /// plain name wins over its Tests sibling (shorter name, less trailing gap), and both
    /// beat LeoEditorTabBar (no run: its "s" is scattered into "swift").
    @Test func lettabsFindsLeoEditorTabsFirst() async {
        let order = await Self.ranked("letabs", Self.tabsFamily)
        #expect(order.first == "macos/Sources/Features/Leo/Editor/LeoEditorTabs.swift")
        let tabs = order.firstIndex(of: "macos/Sources/Features/Leo/Editor/LeoEditorTabs.swift")
        let tests = order.firstIndex(of: "macos/Tests/Leo/Editor/LeoEditorTabsTests.swift")
        let bar = order.firstIndex(of: "macos/Sources/Features/Leo/Editor/UI/LeoEditorTabBar.swift")
        let tabsOK = tabs != nil && tests != nil && bar != nil && tabs! < tests! && tests! < bar!
        #expect(tabsOK, "LeoEditorTabs < LeoEditorTabsTests < LeoEditorTabBar, got \(order)")
        // The lookalike without all letters never appears.
        #expect(!order.contains("macos/Sources/Features/Leo/Editor/LeoEditorReveal.swift"))
    }

    @Test func lettabsHighlightsTheRunAndTheHump() throws {
        let match = try #require(
            LeoPathFuzzyMatcher.score(
                query: "letabs", path: "macos/Sources/Features/Leo/Editor/LeoEditorTabs.swift"))
        #expect(match.nameIndices == [0, 1, 9, 10, 11, 12])
        #expect(match.folderIndices.isEmpty)
    }

    @Test func nameMatchBeatsPathOnlyMatch() throws {
        let inName = try #require(Self.score("tabs", "docs/Tabs.swift"))
        let inFolder = try #require(Self.score("tabs", "tabs/Other.swift"))
        #expect(inName > inFolder)
        let folder = try #require(LeoPathFuzzyMatcher.score(query: "tabs", path: "tabs/Other.swift"))
        #expect(folder.folderIndices == [0, 1, 2, 3])
        #expect(folder.nameIndices.isEmpty)
    }

    /// "By name, then path": any name match ranks above any path-only match, however
    /// good the folder run and however scattered the name match.
    @Test func nameMatchOutranksAFolderRunEvenWhenScattered() async {
        let folderRun = "macos/Settings/General.swift"
        let scatteredName = "macos/Sources/SessionTracingStrings.swift"
        #expect(await Self.ranked("settings", [folderRun, scatteredName]) == [scatteredName, folderRun])
        // Order of input and recency don't lift a path-only match over a name match.
        #expect(await Self.ranked("settings", [scatteredName, folderRun], recents: [folderRun]) == [scatteredName, folderRun])
        let folder = Self.score("settings", folderRun)
        let name = Self.score("settings", scatteredName)
        #expect(folder != nil && name != nil && name! > folder!)
    }

    @Test func pathQueryAcrossSegmentsMatches() throws {
        let match = try #require(LeoPathFuzzyMatcher.score(query: "docs/plans", path: "docs/plans/2026-notes.md"))
        #expect(match.folderIndices.starts(with: [0, 1, 2, 3]))
        #expect(Self.score("docs/plans", "docs/specs/plans.md") != nil)
        let tight = try #require(Self.score("docs/plans", "docs/plans/x.md"))
        let loose = try #require(Self.score("docs/plans", "docs/specs/plans.md"))
        #expect(tight > loose)
    }

    @Test func recencyBreaksTies() async {
        let paths = ["a/Foo.swift", "b/Foo.swift", "c/Foo.swift"]
        #expect(await Self.ranked("foo", paths) == paths)
        #expect(await Self.ranked("foo", paths, recents: ["c/Foo.swift"]).first == "c/Foo.swift")
        #expect(
            await Self.ranked("foo", paths, recents: ["b/Foo.swift", "c/Foo.swift"])
                == ["b/Foo.swift", "c/Foo.swift", "a/Foo.swift"])
    }

    @Test func recencyDoesNotOutrankAFarBetterMatch() async {
        let paths = ["src/Zebra.swift", "src/LeoEditorTabs.swift"]
        let order = await Self.ranked("tabs", paths + ["src/stateBuffers.swift"], recents: ["src/stateBuffers.swift"])
        #expect(order.first == "src/LeoEditorTabs.swift")
    }

    @Test func noSubsequenceIsNil() async {
        #expect(LeoPathFuzzyMatcher.score(query: "zzz", path: "src/Foo.swift") == nil)
        #expect(LeoPathFuzzyMatcher.score(query: "ofo", path: "src/Foo.swift") == nil)
        #expect(LeoPathFuzzyMatcher.score(query: "foooo", path: "src/Foo.swift") == nil)
        #expect(await Self.ranked("zzz", ["src/Foo.swift"]).isEmpty)
    }

    @Test func caseInsensitiveWithAnExactCaseNudge() throws {
        #expect(Self.score("foo", "src/FOO.swift") != nil)
        let exact = try #require(Self.score("Foo", "src/Foo.swift"))
        let folded = try #require(Self.score("Foo", "src/foo.swift"))
        #expect(exact > folded)
    }

    @Test func whitespaceInTheQueryIsIgnored() async {
        #expect(Self.score("leo tabs", "src/LeoTabs.swift") == Self.score("leotabs", "src/LeoTabs.swift"))
        #expect(await Self.ranked("   ", ["a", "b"]).count == 2)
    }

    @Test func deterministicOrder() async {
        let paths = Self.tabsFamily + ["x/Foo.swift", "y/Foo.swift", "z/Foo.swift"]
        let first = await Self.ranked("foo", paths)
        #expect(await Self.ranked("foo", paths) == first)
        #expect(await Self.ranked("foo", paths.reversed()) == first)
        let tabs = await Self.ranked("tabs", Self.tabsFamily)
        #expect(await Self.ranked("tabs", Self.tabsFamily.reversed()) == tabs)
    }

    @Test func limitKeepsTheBest() async {
        let order = await Self.ranked("tabs", Self.tabsFamily, limit: 2)
        #expect(order.count == 2)
        #expect(order == Array(await Self.ranked("tabs", Self.tabsFamily).prefix(2)))
    }

    @Test func emptyQueryListsRecentsThenTheRestInOrder() async {
        let paths = ["a.swift", "b.swift", "c.swift", "d.swift"]
        let out = await LeoPathFuzzyMatcher.rank(
            query: "", paths: paths, recents: ["c.swift", "gone.swift", "a.swift"], limit: 3)
        #expect(out.map(\.path) == ["c.swift", "a.swift", "b.swift"])
        #expect(out.map(\.isRecent) == [true, true, false])
        #expect(out.allSatisfy { $0.match == nil })
    }

    @Test func utf16IndicesOnMultibyteNames() throws {
        let path = "docs/📄 Ünïcode Notes.md"
        let match = try #require(LeoPathFuzzyMatcher.score(query: "notes", path: path))
        let name = "📄 Ünïcode Notes.md"
        let units = Array(name.utf16)
        let picked = String(utf16CodeUnits: match.nameIndices.map { units[$0] }, count: match.nameIndices.count)
        #expect(picked == "Notes")
        #expect(match.nameIndices.first == 11)  // the emoji is two UTF-16 units
        #expect(Self.score("ünï", path) != nil)  // non-ASCII case folding
        #expect(Self.score("ÜNÏ", path) != nil)
    }

    /// Past the parallel threshold the scan is chunked; the answer must equal scoring
    /// every path one by one and sorting.
    @Test func largeListsRankLikeScoringEachPathAlone() async {
        let paths = LeoPathFuzzyMatcherPerformanceTests.syntheticPaths(25_000)
        #expect(paths.count >= LeoPathFuzzyMatcher.parallelThreshold)
        let expected = paths.compactMap { path in
            LeoPathFuzzyMatcher.score(query: "tabs", path: path).map { (path: path, score: $0.score) }
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.path < $1.path }
        .prefix(20)
        let ranked = await LeoPathFuzzyMatcher.rank(query: "tabs", paths: paths, limit: 20)
        #expect(ranked.map(\.path) == expected.map(\.path))
        #expect(ranked.map(\.score) == expected.map(\.score))
    }

    @Test func cancelledRankStopsEarly() async {
        let paths = (0..<5_000).map { "dir\($0)/File\($0).swift" }
        let task = Task { () -> [LeoPathFuzzyMatcher.Ranked] in
            withUnsafeCurrentTask { $0?.cancel() }
            return await LeoPathFuzzyMatcher.rank(query: "file", paths: paths, limit: 10)
        }
        #expect(await task.value.isEmpty)
        // Control: the same call uncancelled finds results.
        #expect(await LeoPathFuzzyMatcher.rank(query: "file", paths: paths, limit: 10).count == 10)
    }
}

/// Release-only: `LEO_PERF=1 swift test -c release --filter LeoPathFuzzyMatcherPerformanceTests`.
struct LeoPathFuzzyMatcherPerformanceTests {
    static let enabled = ProcessInfo.processInfo.environment["LEO_PERF"] == "1"
    static let budget: Duration = .milliseconds(150)

    static func syntheticPaths(_ count: Int) -> [String] {
        let areas = ["Sources", "Tests", "Features", "Editor", "Sidebar", "Terminal", "Changes", "Navigation"]
        let stems = ["LeoEditorTabs", "LeoWorkspaceBrowser", "SurfaceView", "LeoGitWorkspace", "Config", "Tabs", "Row"]
        return (0..<count).map { i in
            let dir = "macos/\(areas[i % 8])/\(areas[(i / 8) % 8])/group\(i / 64 % 97)/sub\(i / 4_000)"
            return "\(dir)/\(stems[i % 7])\(i)\(i % 5 == 0 ? "Tests" : "").swift"
        }
    }

    /// Median of `runs` timed calls, after one warm-up call.
    static func median(of query: String, paths: [String], recents: [String], runs: Int = 5) async -> Duration {
        let clock = ContinuousClock()
        _ = await LeoPathFuzzyMatcher.rank(query: query, paths: paths, recents: recents, limit: 100)
        var samples: [Duration] = []
        for _ in 0..<runs {
            samples.append(
                await clock.measure {
                    _ = await LeoPathFuzzyMatcher.rank(query: query, paths: paths, recents: recents, limit: 100)
                })
        }
        return samples.sorted()[runs / 2]
    }

    @Test(.enabled(if: enabled))
    func scores200kPathsPerQueryWithinBudget() async {
        let paths = Self.syntheticPaths(200_000)
        // A realistic recents list: the editor keeps 10, so the per-match lookup is timed too.
        let recents = (0..<10).map { paths[$0 * 19_997] }
        var worst: Duration = .zero
        for query in ["a", "tabs", "letabs", "leowrk", "macos sidebar cfg", "zzzzz"] {
            let median = await Self.median(of: query, paths: paths, recents: recents)
            print("LEO_PERF median of 5 rank(\"\(query)\") over 200k paths: \(median)")
            worst = max(worst, median)
        }
        #expect(worst < Self.budget, "worst median \(worst) exceeds \(Self.budget)")
    }
}
