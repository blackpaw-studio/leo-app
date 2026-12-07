import AppKit
import Combine
import Testing

@testable import Ghostty

/// The offline item joins the toolbar while the shown row's machine is down, before the toggles
/// (mockup 08a), leaves when it reconnects, and is never in there twice.
@MainActor
struct LeoOfflineToolbarPlacementTests {
    private struct Fixture {
        let window: NSWindow
        let toolbar: LeoAgentToolbar
        let offline = PassthroughSubject<String?, Never>()

        var identifiers: [NSToolbarItem.Identifier] { window.toolbar?.items.map(\.itemIdentifier) ?? [] }
        var offlineCount: Int { identifiers.filter { $0 == .leoOffline }.count }
    }

    private static let togglesAndPills: Set<NSToolbarItem.Identifier> = [
        .leoResetZoom, .leoUpdate, .leoChanges, .leoFiles, .leoBrowser, .leoIDELayout, .leoAgentPane, .leoViewSwitch,
    ]

    private static func makeFixture(hidesItemsInPlace: Bool) -> Fixture {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 600),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let split = NSSplitView(frame: NSRect(x: 0, y: 0, width: 1100, height: 600))
        split.isVertical = true
        split.addArrangedSubview(NSView())
        split.addArrangedSubview(NSView())
        window.contentView = split
        let toolbar = LeoAgentToolbar()
        toolbar.makeActivityView = { NSView() }
        toolbar.makeUpdateView = { NSView() }
        toolbar.hidesItemsInPlace = hidesItemsInPlace
        toolbar.install(on: window)
        toolbar.attach(splitView: split)
        let fixture = Fixture(window: window, toolbar: toolbar)
        toolbar.bind(offline: fixture.offline)
        return fixture
    }

    /// Delivers what the binding hops to the main queue for: a hop queued after theirs runs after them.
    private func deliver() async { await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } } }

    @Test(arguments: [true, false])
    func insertedWhileDownRemovedOnReconnectNeverDuplicated(hidesItemsInPlace: Bool) async throws {
        let fixture = Self.makeFixture(hidesItemsInPlace: hidesItemsInPlace)
        defer { fixture.window.close() }
        #expect(fixture.offlineCount == 0)

        fixture.offline.send("Disconnected \u{00B7} hera unreachable \u{00B7} last seen 4 min ago")
        await deliver()
        #expect(fixture.offlineCount == 1, "\(fixture.identifiers.map(\.rawValue))")
        #expect(fixture.toolbar.offlineItemText == "Disconnected \u{00B7} hera unreachable \u{00B7} last seen 4 min ago")
        let ids = fixture.identifiers
        let position = try #require(ids.firstIndex(of: .leoOffline))
        #expect(ids.firstIndex { Self.togglesAndPills.contains($0) } == position + 1, "just before the toggles: \(ids.map(\.rawValue))")

        // Another age, and a repeat of the same text: still one item, with the new words.
        fixture.offline.send("Disconnected \u{00B7} hera unreachable \u{00B7} last seen 5 min ago")
        fixture.offline.send("Disconnected \u{00B7} hera unreachable \u{00B7} last seen 5 min ago")
        await deliver()
        #expect(fixture.offlineCount == 1)
        #expect(fixture.toolbar.offlineItemText == "Disconnected \u{00B7} hera unreachable \u{00B7} last seen 5 min ago")

        fixture.offline.send(nil)
        await deliver()
        #expect(fixture.offlineCount == 0, "removed once it is back: \(fixture.identifiers.map(\.rawValue))")
        #expect(fixture.toolbar.offlineItemText == nil)
    }
}
