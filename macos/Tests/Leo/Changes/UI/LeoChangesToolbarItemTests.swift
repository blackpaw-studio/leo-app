import AppKit
import Combine
import Testing

@testable import Ghostty
@testable import LeoKit

/// The toolbar's Changes button: "Changes +142 −37" from the list-time totals, lit while the Changes
/// tab is in front, and a click opens (or shows) the tab.
@MainActor
struct LeoChangesToolbarItemTests {
    private func state(changes: LeoToolbarToolState.ChangesInfo?, hasAgent: Bool = true) -> LeoToolbarToolState {
        LeoToolbarToolState(
            hasAgent: hasAgent, browserSettingOn: true, filesOpen: true, browserFront: false, editorHasTabs: false, paneShown: true,
            paneExpanded: false, changes: changes)
    }

    private func drain() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    private func makeToolbar() -> (NSWindow, LeoAgentToolbar, PassthroughSubject<LeoToolbarToolState, Never>) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1400, height: 600), styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 1400, height: 600))
        let toolbar = LeoAgentToolbar()
        toolbar.makeActivityView = { NSView() }
        toolbar.install(on: window)
        let tools = PassthroughSubject<LeoToolbarToolState, Never>()
        toolbar.bind(tools: tools)
        return (window, toolbar, tools)
    }

    @Test func labelNamesTheTotals() {
        let info = LeoToolbarToolState.ChangesInfo(totals: LeoChangeTotals(fileCount: 6, additions: 142, deletions: 37), isFront: false)

        #expect(info.label == "Changes +142 \u{2212}37")
        #expect(LeoToolbarToolState.ChangesInfo(totals: LeoChangeTotals(fileCount: 0, additions: 0, deletions: 0), isFront: false).label == "Changes")
    }

    @Test func theButtonIsAbsentWithoutARepositoryOrAnAgent() {
        #expect(state(changes: nil).changes.isPresent == false)
        let info = LeoToolbarToolState.ChangesInfo(totals: LeoChangeTotals(fileCount: 1, additions: 1, deletions: 0), isFront: false)
        #expect(state(changes: info, hasAgent: false).changes.isEnabled == false)
    }

    @Test func showsTotalsAndOpensTab() async throws {
        let (window, toolbar, tools) = makeToolbar()
        defer { window.close() }
        final class Sent { var actions: [Selector] = [] }
        let sent = Sent()
        toolbar.setToggleSender { action, _ in sent.actions.append(action) }
        let info = LeoToolbarToolState.ChangesInfo(totals: LeoChangeTotals(fileCount: 6, additions: 142, deletions: 37), isFront: false)

        tools.send(state(changes: info))
        await drain()

        let item = try #require(window.toolbar?.items.first { $0.itemIdentifier == .leoChanges })
        #expect(item.image?.accessibilityDescription == "Changes +142 \u{2212}37")
        #expect(item.isEnabled)
        _ = item.target?.perform(item.action, with: item)
        #expect(sent.actions == [#selector(TerminalController.toggleLeoChangesTab(_:))])

        // New totals replace the text; the tab in front lights the button.
        let updated = LeoToolbarToolState.ChangesInfo(totals: LeoChangeTotals(fileCount: 7, additions: 150, deletions: 40), isFront: true)
        tools.send(state(changes: updated))
        await drain()
        #expect(item.image?.accessibilityDescription == "Changes +150 \u{2212}40")
        if #available(macOS 26.0, *) { #expect(item.style == .prominent) }
    }

    @Test func theButtonSitsBeforeFilesInTheDefaultSet() {
        let order = LeoAgentToolbarItems.defaultOrder
        let changes = order.firstIndex(of: .leoChanges)
        let files = order.firstIndex(of: .leoFiles)
        #expect(changes != nil && files != nil && changes! + 1 == files!)
        #expect(LeoAgentToolbarItems.visibilityPriority(for: .leoChanges) == .low)
        #expect(LeoAgentToolbarItems.paletteLabel(for: .leoChanges) == "Changes")
    }
}
