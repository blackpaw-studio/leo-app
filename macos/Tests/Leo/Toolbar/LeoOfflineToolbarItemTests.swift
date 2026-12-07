import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The offline toolbar item (mockup 08a): words from an injected clock, hidden while connected.
@MainActor
struct LeoOfflineToolbarItemTests {
    private let now = Date(timeIntervalSince1970: 10_000)

    @Test func textAndHiddenWhenConnected() {
        let item = LeoOfflineToolbarItem()
        #expect(item.text == nil)

        let host = LeoOfflineHost(machine: "Dionysus", lastSeen: now.addingTimeInterval(-4 * 60))
        item.update(text: LeoOfflineText.toolbar(host, now: now))
        #expect(item.text == "Disconnected \u{00B7} Dionysus unreachable \u{00B7} last seen 4 min ago")

        item.update(text: nil)
        #expect(item.text == nil)
        if #available(macOS 15.0, *) { #expect(item.isHidden) }
    }

    @Test func neverConnectedOmitsLastSeen() {
        let host = LeoOfflineHost(machine: "Dionysus", lastSeen: nil)
        #expect(LeoOfflineText.toolbar(host, now: now) == "Disconnected \u{00B7} Dionysus unreachable")
        #expect(LeoOfflineText.cached(host, now: now) == "Cached")
    }
}
