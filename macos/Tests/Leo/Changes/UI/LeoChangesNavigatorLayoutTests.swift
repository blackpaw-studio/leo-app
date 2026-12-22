import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The changed-file list fills the pane in every scope, with or without the footer under it.
@MainActor
struct LeoChangesNavigatorLayoutTests {
    enum Shown: CaseIterable {
        case allChanges, turn
    }

    private func changedFiles(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, (scroll.documentView as? NSTableView)?.accessibilityLabel() == "Changed files" {
            return scroll
        }
        return view.subviews.lazy.compactMap { changedFiles(in: $0) }.first
    }

    @Test(arguments: Shown.allCases)
    func theFileListFillsThePane(shown: Shown) async throws {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("all.swift")])
        }
        let rig = LeoTurnRig(
            turns: [LeoTurnFixtures.turn(1, preview: "Tune the settings and add limits", undoable: true)], source: source)
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
        pane.changes = rig.model
        let browser = LeoWorkspaceBrowserViewController(model: pane.browser, rowPane: pane)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            window.contentView = nil
            window.close()
        }
        window.contentView = browser.view
        browser.setMode(.changes)
        await rig.open()
        if shown == .turn { await rig.model.setScope(.turn(LeoTurnFixtures.range(1))) }
        await rig.model.settle()
        // The navigator redraws from a main-queue sink.
        await leoWaitUntil { changedFiles(in: browser.view)?.isHidden == false }
        browser.view.layoutSubtreeIfNeeded()

        let list = try #require(changedFiles(in: browser.view))
        let frame = list.convert(list.bounds, to: browser.view)

        #expect(!list.isHidden, "the list shows its one file")
        // Half a point: AppKit rounds frames to backing pixels.
        #expect(abs(frame.minX) <= 0.5, "\(shown): \(frame) in \(browser.view.bounds)")
        #expect(abs(frame.maxX - browser.view.bounds.width) <= 0.5, "\(shown): \(frame) in \(browser.view.bounds)")
    }
}
