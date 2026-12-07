import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The workspace navigator while its machine is down (mockup 08a): "Cached N min ago",
/// from an injected clock, and gone again once the machine is back.
@MainActor
struct LeoWorkspaceBrowserOfflineTests {
    @Test func cachedAge() async throws {
        let hera = LeoHostID.remote("hera")
        let now = Date(timeIntervalSince1970: 50_000)
        let model = LeoWorkspaceBrowserModel(makeAccess: { _ in LeoFileAccessor.local() }, openFile: { _ in .opened })
        let browser = LeoWorkspaceBrowserViewController(model: model, now: { now })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentViewController = browser
        await model.open(LeoEditorAgentContext(host: hera, name: "leo-app", workspace: NSTemporaryDirectory()))

        browser.sync()
        #expect(browser.cachedNote == nil, "reachable: no note")

        model.setHostOutages([hera: LeoOfflineHost(machine: "hera", lastSeen: now.addingTimeInterval(-4 * 60))])
        browser.sync()
        #expect(browser.cachedNote == "Cached 4 min ago")

        // Another machine's outage says nothing about this root.
        model.setHostOutages([.remote("other"): LeoOfflineHost(machine: "other", lastSeen: now)])
        browser.sync()
        #expect(browser.cachedNote == nil)

        window.close()
        await model.close()
    }
}
