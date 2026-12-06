import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// The two editor groups on screen: what the window shows and what the row's
/// pane says has focus agree, and the second group's view outlives the
/// agent browser coming in front of it.
@MainActor
struct LeoEditorGroupsViewTests {
    private static let agentA = LeoRowKey.agent(LeoAgentIdentity(host: .local, name: "alpha"))

    @MainActor private final class Harness {
        let presence = FakePresence()
        let panes: LeoRowPanes
        let split: LeoSplitViewController
        let window: NSWindow

        init() {
            panes = LeoRowPanes(makeAccess: { _ in LeoFileAccessor.local() }, confirm: { _, _ in .discard }, presence: presence)
            panes.activate(LeoEditorGroupsViewTests.agentA)
            split = LeoSplitViewControllerFactory.make(
                isSidebarVisible: false, preferredWidth: 240, onDividerWidthChange: { _ in },
                sidebar: AnyView(Color.clear), detail: AnyView(Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)),
                panes: panes
            ).controller
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1_400, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentViewController = split
            window.setContentSize(NSSize(width: 1_400, height: 700))
            layout()
        }

        var pane: LeoRowPane { panes.active }
        var strip: LeoEditorTabsViewController? {
            split.splitViewItems[3].leoPaneContainer?.activeChild as? LeoEditorTabsViewController
        }

        func layout() { window.contentView?.layoutSubtreeIfNeeded() }

        /// Opens `a` in the primary and `b` to the side, with both groups showing.
        func openTwoGroups(_ a: String, _ b: String) async throws {
            try await pane.tabs.open(LeoEditorFileID(host: .local, path: a))
            try await pane.openToSide(LeoEditorFileID(host: .local, path: b))
            #expect(await eventually { self.strip?.secondaryStrip != nil })
            layout()
        }

        func close() async {
            await panes.releaseAll()
            window.close()
        }
    }

    private func file(_ path: String) -> LeoEditorFileID { LeoEditorFileID(host: .local, path: path) }

    @Test
    func filesOpensIntoAShownGroupWhileTheAgentBrowserHidesTheSecond() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = Harness()
            try await harness.openTwoGroups(try sandbox.file("a.txt", "a"), try sandbox.file("b.txt", "b"))
            let pane = harness.pane
            #expect(pane.focusedGroup == .secondary)

            // The browser comes in front: the second group's view is dropped.
            #expect(harness.panes.openAgentBrowser(for: Self.agentA))
            #expect(await eventually { harness.strip?.secondaryStrip == nil })

            // Close Editor Tab and Files act on what is on screen: the primary.
            #expect(pane.focused === pane.tabs)
            #expect(harness.strip?.focusedGroupController === harness.strip)
            try await pane.focused.open(file(try sandbox.file("c.txt", "c")))
            #expect(await eventually { pane.content == .editor })
            #expect(pane.tabs.tab(for: file(sandbox.root + "/c.txt")) != nil)
            await harness.close()
        }
    }

    @Test
    func theSecondGroupsOwnFocusRequestBringsTheEditorInFrontOfTheBrowser() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = Harness()
            try await harness.openTwoGroups(try sandbox.file("a.txt", "a"), try sandbox.file("b.txt", "b"))
            let pane = harness.pane
            #expect(harness.panes.openAgentBrowser(for: Self.agentA))
            #expect(pane.content == .agentBrowser)

            pane.secondary?.select(try #require(pane.secondary?.selected))

            #expect(pane.content == .editor)
            await harness.close()
        }
    }

    @Test
    func aSecondGroupTheWindowDoesNotShowNeverHoldsFocus() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = Harness()
            try await harness.openTwoGroups(try sandbox.file("a.txt", "a"), try sandbox.file("b.txt", "b"))
            let pane = harness.pane
            #expect(pane.focused === pane.secondary)

            pane.setSecondaryHidden(true)
            #expect(pane.effectiveFocusedGroup == .primary)
            #expect(pane.focused === pane.tabs)

            pane.setSecondaryHidden(false)
            #expect(pane.focused === pane.secondary)
            await harness.close()
        }
    }
    @Test
    func theSecondGroupKeepsItsCaretWhenTheBrowserComesAndGoes() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let harness = Harness()
            let text = (1...50).map { "line \($0)" }.joined(separator: "\n")
            try await harness.openTwoGroups(try sandbox.file("a.txt", "a"), try sandbox.file("b.txt", text))
            let caret = NSRange(location: 20, length: 0)
            try #require(harness.strip?.secondaryStrip?.shown).textView.setSelectedRange(caret)

            #expect(harness.panes.openAgentBrowser(for: Self.agentA))
            #expect(await eventually { harness.strip?.secondaryStrip == nil })
            harness.pane.showEditor()
            #expect(await eventually { harness.strip?.secondaryStrip != nil })
            harness.layout()

            #expect(harness.strip?.secondaryStrip?.shown?.textView.selectedRange() == caret)
            await harness.close()
        }
    }
}

/// Polls until the window has caught up with the model (its updates hop the main queue).
@MainActor private func eventually(_ timeout: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
