import AppKit
import Combine
import Testing

@testable import Ghostty
@testable import LeoKit

/// The navigator's mode switcher (Files, Changes) and the Changes navigator it shows.
@MainActor
struct LeoNavigatorModeTests {
    @MainActor private struct Rig {
        let pane: LeoRowPane
        let changes: LeoChangesRig
        let browser: LeoWorkspaceBrowserViewController

        init(files: [LeoChangedFile] = [], withModel: Bool = true, badges: [String: LeoGitBadge] = [:]) {
            pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            changes = LeoChangesRig(
                LeoFakeChangesSource {
                    $0.lists[.allChanges] = LeoChangesFixtures.set(files)
                    $0.loaded = Dictionary(
                        uniqueKeysWithValues: files.map {
                            ($0.path, LeoChangesFixtures.loaded($0.path, add: $0.additions, del: $0.deletions, status: $0.diff.status))
                        })
                    $0.probe = LeoChangesProbe(head: "h1", entries: [], badges: badges)
                })
            if withModel { pane.changes = changes.model }
            browser = LeoWorkspaceBrowserViewController(model: pane.browser, rowPane: pane)
            browser.loadViewIfNeeded()
        }
    }

    private static let files = [
        LeoChangesFixtures.listed("macos/A.swift", add: 38, del: 14), LeoChangesFixtures.listed("macos/B.swift", add: 46, del: 0, status: .added),
        LeoChangesFixtures.listed("C.md", add: 1, del: 1),
    ]

    @Test func switchesFilesAndChanges() {
        let rig = Rig(files: Self.files)

        #expect(rig.browser.mode == .files)
        #expect(rig.browser.modeSwitcher.modes == [.files, .changes])
        #expect(rig.browser.isShowingFiles && !rig.browser.isShowingChanges)

        rig.browser.setMode(.changes)
        #expect(rig.browser.mode == .changes)
        #expect(rig.browser.modeSwitcher.selectedMode == .changes)
        #expect(rig.browser.isShowingChanges && !rig.browser.isShowingFiles)

        rig.browser.setMode(.files)
        #expect(rig.browser.modeSwitcher.selectedMode == .files)
        #expect(rig.browser.isShowingFiles && !rig.browser.isShowingChanges)
    }

    @Test func aRowWithoutChangesOffersOnlyFiles() {
        let rig = Rig(withModel: false)

        #expect(rig.browser.modeSwitcher.modes == [.files])
        rig.browser.setMode(.changes)
        #expect(rig.browser.mode == .files)
    }

    @Test func theChangesIconCarriesTheFileCount() async {
        let rig = Rig(files: Self.files)
        #expect(rig.browser.modeSwitcher.badgeCount == 0)

        await rig.changes.model.open()
        await leoWaitUntil { rig.browser.modeSwitcher.badgeCount == 3 }

        #expect(rig.browser.modeSwitcher.badgeCount == 3)
    }

    @Test func changesPollsOnlyWhileItsNavigatorOrTabIsOnScreen() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = Rig(files: Self.files)
            await rig.pane.browser.open(LeoEditorAgentContext(host: .local, name: "alfred", workspace: sandbox.root))
            await rig.changes.model.open()
            rig.changes.working.send(true)
            #expect(!rig.changes.model.isPolling)

            rig.browser.setMode(.changes)
            #expect(rig.changes.model.isPolling)

            rig.browser.setMode(.files)
            #expect(!rig.changes.model.isPolling)

            rig.pane.showChanges()
            #expect(rig.changes.model.isPolling)

            rig.pane.showEditor()
            #expect(!rig.changes.model.isPolling)

            // A row the window isn't showing never polls.
            rig.pane.showChanges()
            rig.pane.setOnScreen(false)
            #expect(!rig.changes.model.isPolling)
            await rig.pane.release()
        }
    }

    // MARK: The Changes navigator

    @Test func theNavigatorShowsScopeSummaryRowsAndFooter() async throws {
        let rig = Rig(files: Self.files, badges: ["macos/A.swift": .modified, "C.md": .modified])
        await rig.changes.model.open()
        rig.browser.setMode(.changes)
        let navigator = try #require(rig.browser.changesNavigator)

        #expect(navigator.scopeTitle == "All changes")
        #expect(navigator.scopeSubtitle == "main\u{2026}feat + uncommitted")
        #expect(navigator.summaryText == "3 files +85 \u{2212}15 \u{00B7} 0 of 3 viewed")
        #expect(navigator.rowTitles == ["A.swift", "B.swift", "C.md"])
        #expect(navigator.footerText == "2 files have uncommitted edits")
    }

    @Test func selectingARowSelectsItsFileAndShowsTheChangesTab() async throws {
        let rig = Rig(files: Self.files)
        await rig.changes.model.open()
        rig.browser.setMode(.changes)
        let navigator = try #require(rig.browser.changesNavigator)

        navigator.selectRow(1)

        #expect(rig.changes.model.selectedPath == "macos/B.swift")
        #expect(rig.pane.content == .changes)
    }

    @Test func theViewedCircleTogglesViewed() async throws {
        let rig = Rig(files: Self.files)
        await rig.changes.model.open()
        rig.browser.setMode(.changes)
        let navigator = try #require(rig.browser.changesNavigator)

        navigator.toggleViewed(row: 2)

        #expect(rig.changes.model.isViewed("C.md"))
        #expect(navigator.summaryText.hasSuffix("1 of 3 viewed"))
    }

    @Test func commitSwitchesToTheUncommittedScope() async throws {
        let rig = Rig(files: Self.files, badges: ["C.md": .modified])
        await rig.changes.model.open()
        rig.browser.setMode(.changes)
        let navigator = try #require(rig.browser.changesNavigator)

        await navigator.commitClicked()

        #expect(rig.changes.model.scope == .uncommitted)
    }

    @Test func aRepositoryThatIsntOneSaysSo() async throws {
        let rig = Rig()
        rig.changes.source.update { $0.root = nil }
        await rig.changes.model.open()
        rig.browser.setMode(.changes)
        let navigator = try #require(rig.browser.changesNavigator)

        #expect(navigator.emptyMessage == "This folder isn\u{2019}t a git repository.")
    }

    @Test func noFilesChangedSaysSo() async throws {
        let rig = Rig(files: [])
        await rig.changes.model.open()
        rig.browser.setMode(.changes)
        let navigator = try #require(rig.browser.changesNavigator)

        #expect(navigator.emptyMessage == "No changes.")
        #expect(navigator.rowTitles.isEmpty)
    }
}
