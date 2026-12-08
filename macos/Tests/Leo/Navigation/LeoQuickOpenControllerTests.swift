import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Quick Open's model (spec 03a): what the list shows for a query, what each action opens,
/// and how it behaves while the machine is offline or a listed file is gone.
@MainActor
struct LeoQuickOpenControllerTests {
    private static let root = "/w/leo-app"
    private static let tabs = "macos/Sources/Features/Leo/Editor/LeoEditorTabs.swift"
    private static let paths = [
        "README.md",
        tabs,
        "macos/Sources/Features/Leo/Editor/UI/LeoEditorTabsViewController.swift",
        "macos/Sources/Features/Leo/Editor/UI/LeoEditorTabBar.swift",
        "macos/Tests/Leo/Editor/LeoEditorTabsTests.swift",
    ]

    private struct Opened: Equatable {
        let file: LeoEditorFileID
        let line: Int?
        let toSide: Bool
    }

    @MainActor private final class World {
        var paths: [String]
        var recents: [LeoEditorFileID] = []
        var openFiles: Set<LeoEditorFileID> = []
        var current: LeoEditorFileID?
        var badges: [String: LeoGitBadge] = [:]
        var isOffline = false
        var openError: (any Error)?
        var opened: [Opened] = []
        var revealed: [String] = []
        var loads = 0
        var finished = 0
        var isTruncated = false

        init(paths: [String]) { self.paths = paths }

        func list() -> LeoLoadedFileList {
            LeoLoadedFileList(list: LeoFileList(paths: paths, isTruncated: isTruncated), origin: .git)
        }
    }

    private func file(_ relative: String) -> LeoEditorFileID {
        LeoEditorFileID(host: .local, path: "\(Self.root)/\(relative)")
    }

    private func make(
        _ world: World, rank: LeoQuickOpenController.Ranker? = nil
    ) -> (LeoQuickOpenController, LeoQuickOpenFileCache) {
        let cache = LeoQuickOpenFileCache(load: {
            world.loads += 1
            return world.list()
        })
        let environment = LeoQuickOpenEnvironment(
            host: .local, root: Self.root, workspaceName: "leo-app", machineName: "Dionysus",
            recents: { world.recents }, openFiles: { world.openFiles }, currentFile: { world.current },
            badges: { world.badges }, isHostOffline: { world.isOffline },
            open: { file, line, toSide in
                if let error = world.openError { throw error }
                world.opened.append(Opened(file: file, line: line, toSide: toSide))
            },
            reveal: { world.revealed.append($0) })
        let controller = rank.map { LeoQuickOpenController(environment: environment, cache: cache, rank: $0) }
            ?? LeoQuickOpenController(environment: environment, cache: cache)
        controller.onFinish = { world.finished += 1 }
        return (controller, cache)
    }

    @Test
    func emptyQueryShowsRecents() async {
        let world = World(paths: Self.paths)
        world.recents = [
            LeoEditorFileID(host: .remote("Hestia"), path: "\(Self.root)/README.md"),
            file("macos/Tests/Leo/Editor/LeoEditorTabsTests.swift"),
            LeoEditorFileID(host: .local, path: "/elsewhere/README.md"),
        ]
        let (controller, _) = make(world)

        await controller.present()

        #expect(controller.rows.first?.path == "macos/Tests/Leo/Editor/LeoEditorTabsTests.swift")
        #expect(controller.rows.first?.isRecent == true)
        #expect(controller.rows.count == Self.paths.count)
        #expect(controller.rows.dropFirst().allSatisfy { !$0.isRecent })
    }

    @Test
    func titleNamesTheWorkspaceMachineAndFileCount() async {
        let world = World(paths: Self.paths)
        let (controller, _) = make(world)

        await controller.present()

        #expect(controller.title == "leo-app on Dionysus · 5 files")
        #expect(controller.isTruncated == false)
    }

    @Test
    func lettabsOpensLeoEditorTabsAtLine44() async {
        let world = World(paths: Self.paths)
        let (controller, _) = make(world)
        await controller.present()

        controller.setQuery("lettabs:44")
        await controller.settled()
        await controller.accept(.editor)

        #expect(controller.rows.first?.path == Self.tabs)
        #expect(world.opened == [Opened(file: file(Self.tabs), line: 44, toSide: false)])
        #expect(world.finished == 1)
    }

    @Test
    func optionReturnOpensToTheSide() async {
        let world = World(paths: Self.paths)
        let (controller, _) = make(world)
        await controller.present()
        controller.setQuery("readme")
        await controller.settled()

        await controller.accept(.side)

        #expect(world.opened == [Opened(file: file("README.md"), line: nil, toSide: true)])
    }

    @Test
    func commandReturnRevealsTheSelectedFileInFiles() async {
        let world = World(paths: Self.paths)
        let (controller, _) = make(world)
        await controller.present()
        controller.setQuery("readme")
        await controller.settled()

        await controller.accept(.reveal)

        #expect(world.revealed == ["\(Self.root)/README.md"])
        #expect(world.opened.isEmpty)
        #expect(world.finished == 1)
    }

    @Test
    func bareColonLineGoesToLineInCurrentFile() async {
        let world = World(paths: Self.paths)
        world.current = file("README.md")
        let (controller, _) = make(world)
        await controller.present()

        controller.setQuery(":12")
        await controller.settled()
        await controller.accept(.editor)

        #expect(controller.rows.isEmpty)
        #expect(world.opened == [Opened(file: file("README.md"), line: 12, toSide: false)])
    }

    @Test
    func bareColonLineWithNoOpenFileSaysSo() async {
        let world = World(paths: Self.paths)
        let (controller, _) = make(world)
        await controller.present()

        controller.setQuery(":12")
        await controller.settled()
        await controller.accept(.editor)

        #expect(world.opened.isEmpty)
        #expect(controller.notice == "No file is open to go to line 12 in.")
    }

    @Test
    func modifiedTagFromBadges() async {
        let world = World(paths: Self.paths)
        world.badges = ["\(Self.root)/README.md": .modified, "/elsewhere/\(Self.tabs)": .modified]
        let (controller, _) = make(world)

        await controller.present()

        #expect(controller.rows.filter(\.isModified).map(\.path) == ["README.md"])
    }

    @Test
    func offlineUsesCachedAndRefusesUnopened() async {
        let world = World(paths: Self.paths)
        let (controller, cache) = make(world)
        await cache.refresh()
        world.isOffline = true

        await controller.present()
        controller.setQuery("readme")
        await controller.settled()
        await controller.accept(.editor)

        #expect(world.loads == 1, "an offline machine isn't listed again")
        #expect(controller.isCached)
        #expect(world.opened.isEmpty)
        #expect(controller.notice == "Dionysus is offline")

        world.openFiles = [file("README.md")]
        await controller.accept(.editor)

        #expect(world.opened == [Opened(file: file("README.md"), line: nil, toSide: false)])
    }

    @Test
    func deletedEntryDropsFromCache() async {
        let world = World(paths: Self.paths)
        let (controller, cache) = make(world)
        await controller.present()
        controller.setQuery("readme")
        await controller.settled()
        world.openError = LeoFileAccessError.notFound(path: "\(Self.root)/README.md")

        await controller.accept(.editor)
        await controller.settled()

        #expect(controller.notice == "This file no longer exists")
        #expect(cache.loaded?.paths.contains("README.md") == false)
        #expect(controller.rows.isEmpty)
        #expect(world.finished == 0, "the panel stays to say why")
    }

    @Test
    func anotherOpenFailureShowsItsReason() async {
        let world = World(paths: Self.paths)
        let (controller, cache) = make(world)
        await controller.present()
        controller.setQuery("readme")
        await controller.settled()
        world.openError = LeoFileAccessError.permissionDenied(path: "\(Self.root)/README.md")

        await controller.accept(.editor)

        #expect(controller.notice?.isEmpty == false)
        #expect(controller.notice != "This file no longer exists")
        #expect(cache.loaded?.paths.contains("README.md") == true)
    }

    @Test
    func badgeKeySetChangeRefreshesList() async {
        let world = World(paths: Self.paths)
        let (controller, cache) = make(world)
        await controller.present()
        await cache.noteBadges([:])
        #expect(world.loads == 1)

        world.paths.append("scratch-notes.md")
        await cache.noteBadges(["\(Self.root)/README.md": .modified])
        #expect(world.loads == 1, "a modified file was already listed")

        await cache.noteBadges(["\(Self.root)/README.md": .modified, "\(Self.root)/scratch-notes.md": .untracked])
        await controller.settled()

        #expect(world.loads == 2)
        #expect(controller.rows.map(\.path).contains("scratch-notes.md"))

        await cache.noteBadges(["\(Self.root)/README.md": .modified])
        #expect(world.loads == 3, "losing an untracked file changes the list too")
    }

    @Test
    func newerQueryCancelsOlder() async {
        let world = World(paths: Self.paths)
        let gate = Gate()
        let (controller, _) = make(world, rank: { query, paths, _, _ in
            if query == "slow" { await gate.wait() }
            return paths.filter { $0.localizedCaseInsensitiveContains(query) }.map {
                LeoPathFuzzyMatcher.Ranked(path: $0, score: 1, match: nil, isRecent: false)
            }
        })
        await controller.present()

        controller.setQuery("slow")
        controller.setQuery("readme")
        await controller.settled()
        #expect(controller.rows.map(\.path) == ["README.md"])

        await gate.open()
        await Task.yield()
        await controller.settled()
        #expect(controller.rows.map(\.path) == ["README.md"], "the older ranking never lands")
        #expect(controller.query == "readme")
    }

    // MARK: - Acting on what the list shows

    @Test
    func acceptRightAfterTypingWaitsForTheRankingItActsOn() async {
        let world = World(paths: Self.paths)
        let gate = Gate()
        let (controller, _) = make(world, rank: { query, paths, _, _ in
            if query == "lettabs" {
                await gate.wait()
                return [LeoPathFuzzyMatcher.Ranked(path: Self.tabs, score: 1, match: nil, isRecent: false)]
            }
            return paths.map { LeoPathFuzzyMatcher.Ranked(path: $0, score: 0, match: nil, isRecent: false) }
        })
        await controller.present()

        controller.setQuery("lettabs:44")
        let accepted = Task { await controller.accept(.editor) }
        for _ in 0..<10 { await Task.yield() }
        #expect(world.opened.isEmpty, "↩ doesn't act on the rows of the query before")

        await gate.open()
        await accepted.value

        #expect(world.opened == [Opened(file: file(Self.tabs), line: 44, toSide: false)])
    }

    @Test
    func anIdenticalRefreshKeepsTheSelection() async {
        let world = World(paths: Self.paths)
        let (controller, cache) = make(world)
        await controller.present()
        controller.moveSelection(by: 2)
        let chosen = controller.rows[2].path

        await cache.refresh()
        await controller.settled()

        #expect(controller.selectedIndex == 2)
        #expect(controller.rows[controller.selectedIndex].path == chosen)
    }

    @Test
    func aChangedRefreshThatStillHasTheSelectedPathKeepsIt() async {
        let world = World(paths: Self.paths)
        let (controller, cache) = make(world)
        await controller.present()
        controller.moveSelection(by: 2)
        let chosen = controller.rows[2].path

        world.paths.insert("00-new.md", at: 0)
        await cache.refresh()
        await controller.settled()

        #expect(controller.rows[controller.selectedIndex].path == chosen)
        #expect(controller.selectedIndex == 3, "the new file went in above it")
    }

    @Test
    func aRefreshWithoutTheSelectedPathFallsBackToTheFirstRow() async {
        let world = World(paths: Self.paths)
        let (controller, cache) = make(world)
        await controller.present()
        controller.moveSelection(by: 2)
        let chosen = controller.rows[2].path

        world.paths.removeAll { $0 == chosen }
        await cache.refresh()
        await controller.settled()

        #expect(controller.selectedIndex == 0)
    }

    @Test
    func aNewQueryStartsAtTheTopAgain() async {
        let world = World(paths: Self.paths)
        let (controller, _) = make(world)
        await controller.present()
        controller.moveSelection(by: 2)

        controller.setQuery("swift")
        await controller.settled()

        #expect(controller.selectedIndex == 0)
    }

    @Test
    func theTruncationNoteNamesTheRealCount() async {
        let world = World(paths: Self.paths)
        world.isTruncated = true
        let (controller, _) = make(world)

        await controller.present()

        #expect(controller.truncationNote == "Showing the first 5 files")
        world.isTruncated = false
        let (whole, _) = make(world)
        await whole.present()
        #expect(whole.truncationNote == nil)
    }

    @Test
    func arrowsMoveTheSelectionWithinTheList() async {
        let world = World(paths: Self.paths)
        let (controller, _) = make(world)
        await controller.present()

        controller.moveSelection(by: -1)
        #expect(controller.selectedIndex == 0)
        controller.moveSelection(by: 2)
        #expect(controller.selectedIndex == 2)
        controller.moveSelection(by: 99)
        #expect(controller.selectedIndex == Self.paths.count - 1)
    }
}

/// Holds a fake ranking until the test opens it.
private actor Gate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        isOpen = true
        continuation?.resume()
        continuation = nil
    }
}
