import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A tab whose file is in conflict with the disk, or was deleted, wears a
/// warning icon (agent-edit spec, 06b): the user sees it without opening the
/// tab.
@MainActor
struct LeoEditorTabBarTests {
    @MainActor private struct Rig {
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
        let strip: LeoEditorTabsViewController

        init() {
            strip = LeoEditorTabsViewController(tabs: pane.tabs, rowPane: pane)
            strip.loadViewIfNeeded()
        }

        var warnings: [Bool] { strip.tabBar.items.map(\.hasWarning) }
    }

    private func drain() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    @Test func warningIconOnConflict() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = Rig()
            _ = try await rig.pane.tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "one")))
            _ = try await rig.pane.tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file("b.txt", "b")))
            await drain()
            let document = try #require(rig.pane.tabs.tabs.first?.document)
            #expect(rig.warnings == [false, false])

            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            #expect(await document.checkDisk() == .conflict)
            await leoWaitUntil { rig.warnings == [true, false] }
            #expect(rig.warnings == [true, false])
            let button = try #require(rig.strip.tabBar.buttons.first)
            #expect(button.warningIcon.isHidden == false)
            #expect(button.accessibilityLabel()?.contains("needs attention") == true)
            #expect(rig.strip.tabBar.buttons.last?.warningIcon.isHidden == true)

            #expect(await document.keepMine() == .saved)
            await leoWaitUntil { rig.warnings == [false, false] }
            #expect(rig.warnings == [false, false])
            #expect(button.warningIcon.isHidden)
            await rig.pane.release()
        }
    }

    @Test func warningIconWhenDeleted() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = Rig()
            _ = try await rig.pane.tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "one")))
            _ = try await rig.pane.tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file("b.txt", "b")))
            await drain()
            let document = try #require(rig.pane.tabs.tabs.first?.document)

            try FileManager.default.removeItem(atPath: sandbox.path("a.txt"))
            #expect(await document.checkDisk() == .deleted)
            await leoWaitUntil { rig.warnings == [true, false] }
            #expect(rig.warnings == [true, false])

            #expect(await document.restore() == .saved)
            await leoWaitUntil { rig.warnings == [false, false] }
            #expect(rig.warnings == [false, false])
            await rig.pane.release()
        }
    }
}
