import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Past 1,000 files the review lists and loads only the first thousand; "Show All" lifts the cap.
@MainActor
struct LeoFileLimitLoadTests {
    private typealias Fx = LeoChangesFixtures

    private static func paths(_ count: Int) -> [String] { (0..<count).map { String(format: "f%04d.swift", $0) } }

    private func opened(_ count: Int) async -> LeoChangesRig {
        let paths = Self.paths(count)
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set(paths.map { Fx.listed($0) })
            for path in paths { state.loaded[path] = Fx.loaded(path) }
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        return rig
    }

    @Test func onlyTheFirstThousandFilesHaveTheirDiffsFetched() async {
        let rig = await opened(1_037)

        let fetched = Set(rig.source.diffCalls.flatMap { $0 })
        #expect(fetched.count == 1_000)
        #expect(!fetched.contains("f1036.swift"))
        #expect(rig.model.files.last?.state == .listed, "a hidden file stays listed")
        #expect(rig.model.files.last?.additions == 1, "with its numstat totals")
        #expect(rig.model.loadProgress == nil, "the files nobody asked for are not waited on")
    }

    @Test func showAllLiftsTheCapAndLoadsOnlyTheRest() async {
        let rig = await opened(1_037)
        #expect(rig.model.hiddenFileCount == 37)
        rig.source.clearCalls()

        await rig.model.showAllFiles()

        #expect(rig.model.hiddenFileCount == 0)
        #expect(rig.model.visibleFiles.count == 1_037)
        let fetched = Set(rig.source.diffCalls.flatMap { $0 })
        #expect(fetched == Set(Self.paths(1_037).suffix(37)), "the thousand already loaded are not fetched again")
        #expect(rig.model.files.allSatisfy { $0.state == .loaded })
    }

    @Test func aNewScopeIsCappedAgain() async {
        let rig = await opened(1_037)
        await rig.model.showAllFiles()
        #expect(rig.model.hiddenFileCount == 0)
        rig.source.update { state in
            state.lists[.uncommitted] = Fx.set(Self.paths(1_037).map { Fx.listed($0) }, scope: .uncommitted)
        }

        await rig.model.setScope(.uncommitted)

        #expect(rig.model.hiddenFileCount == 37, "Show All was for that list")
    }

    @Test func theNavigatorOffersShowAllAsAButtonThatLoadsTheRest() async {
        let rig = await opened(1_037)
        let navigator = LeoChangesNavigatorViewController(model: rig.model)
        navigator.loadViewIfNeeded()
        navigator.sync()
        #expect(navigator.moreText == "and 37 more \u{00B7} Show All")

        navigator.pressShowAll()
        await leoWaitUntil { rig.model.hiddenFileCount == 0 }
        await rig.model.settle()
        navigator.sync()

        #expect(navigator.moreText == nil)
        #expect(navigator.rowTitles.count == 1_037)
    }
}
