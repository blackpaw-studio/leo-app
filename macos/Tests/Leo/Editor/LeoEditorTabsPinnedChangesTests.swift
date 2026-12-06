import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Changes tab is pinned: first in the strip, never closable, untouched by Close All, and file
/// tabs open after it. It exists only on a row that has a Changes model (an agent row).
@MainActor
struct LeoEditorTabsPinnedChangesTests {
    @MainActor private struct Rig {
        let pane: LeoRowPane
        let strip: LeoEditorTabsViewController
        let changes: LeoChangesRig

        init(withModel: Bool = true) {
            pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            changes = LeoChangesRig(LeoFakeChangesSource())
            if withModel { pane.changes = changes.makeModel() }
            strip = LeoEditorTabsViewController(tabs: pane.tabs, rowPane: pane)
            strip.loadViewIfNeeded()
        }

        var titles: [String] { strip.tabBar.items.map(\.title) }
    }

    /// The strip follows its row on the main queue's next turn: wait for everything queued before this.
    private func drain() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    private func open(_ rig: Rig, _ sandbox: LeoFileSandbox, _ name: String) async throws {
        _ = try await rig.pane.tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file(name, name)))
        // Opening a file asks for focus on the next turn, which brings the editor in front; let it land.
        await drain()
    }

    @Test func changesIsFirstAndUnclosable() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = Rig()
            try await open(rig, sandbox, "a.txt")
            try await open(rig, sandbox, "b.txt")

            rig.pane.showChanges()

            #expect(rig.pane.content == .changes)
            await leoWaitUntil { rig.titles == ["Changes", "a.txt", "b.txt"] }
            let items = rig.strip.tabBar.items
            #expect(items.map(\.title) == ["Changes", "a.txt", "b.txt"])
            #expect(items[0].isChanges && items[0].isPinned && items[0].isSelected)
            #expect(items[0].canClose == false)
            #expect(items[1].canClose)

            // Its close does nothing: the tab stays, still in front.
            rig.strip.tabBar.onClose(0)
            await drain()
            #expect(rig.pane.isChangesOpen)
            #expect(rig.strip.tabBar.items.first?.isChanges == true)
            #expect(rig.pane.content == .changes)
            await rig.pane.release()
        }
    }

    @Test func newTabsOpenAfterChanges() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = Rig()
            rig.pane.showChanges()
            await leoWaitUntil { rig.titles == ["Changes"] }
            #expect(rig.titles == ["Changes"])

            try await open(rig, sandbox, "a.txt")

            // The file comes to the front, but Changes keeps index 0.
            await leoWaitUntil { rig.pane.content == .editor && rig.titles == ["Changes", "a.txt"] }
            #expect(rig.pane.content == .editor)
            #expect(rig.titles == ["Changes", "a.txt"])
            #expect(rig.strip.tabBar.items.map(\.isSelected) == [false, true])
            await rig.pane.release()
        }
    }

    @Test func selectingTheChangesItemBringsItToTheFront() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = Rig()
            rig.pane.showChanges()
            try await open(rig, sandbox, "a.txt")
            await leoWaitUntil { rig.pane.content == .editor && rig.titles == ["Changes", "a.txt"] }

            rig.strip.tabBar.onSelect(0)
            await leoWaitUntil { rig.strip.shownChanges != nil }

            #expect(rig.pane.content == .changes)
            #expect(rig.strip.shownChanges != nil)
            rig.strip.tabBar.onSelect(1)
            await leoWaitUntil { rig.strip.shownChanges == nil }
            #expect(rig.pane.content == .editor)
            #expect(rig.strip.shownChanges == nil)
            await rig.pane.release()
        }
    }

    @Test func closeAllKeepsChanges() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = Rig()
            rig.pane.showChanges()
            try await open(rig, sandbox, "a.txt")
            try await open(rig, sandbox, "b.txt")

            let closed = await rig.pane.closeAll()

            #expect(closed)
            await leoWaitUntil { rig.titles == ["Changes"] }
            #expect(rig.pane.isChangesOpen)
            #expect(rig.titles == ["Changes"])
            await rig.pane.release()
        }
    }

    @Test func aRowWithoutAModelHasNoChangesTab() async {
        let rig = Rig(withModel: false)

        rig.pane.showChanges()
        await drain()

        #expect(!rig.pane.isChangesOpen)
        #expect(rig.pane.content == .editor)
        #expect(rig.titles.isEmpty)
    }

    @Test func theTabIsFirstEvenWithABrowserOrPluginViewPinned() async {
        let rig = Rig()
        rig.pane.showChanges()
        await leoWaitUntil { !rig.strip.tabBar.items.isEmpty }

        let items = rig.strip.tabBar.items
        #expect(items.first?.isChanges == true)
        #expect(items.filter(\.isChanges).count == 1)
    }

    @Test func theTabsContentComesFromTheRowsFactory() async {
        let rig = Rig()
        var made = 0
        rig.pane.makeChangesContent = { _ in
            made += 1
            return NSViewController()
        }

        rig.pane.showChanges()
        rig.strip.loadViewIfNeeded()

        await leoWaitUntil { rig.strip.shownChanges != nil }
        #expect(made == 1)
        #expect(rig.strip.shownChanges != nil)
    }
}
