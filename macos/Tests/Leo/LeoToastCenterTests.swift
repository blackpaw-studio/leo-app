import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The toast center announces, opens and expires toasts; the overlay host keeps
/// the column in the key Leo window.
@MainActor struct LeoToastCenterTests {
    private let clock = LeoStepClock()
    private let announced = Recorder<String>()
    private let opened = Recorder<LeoToastTarget>()
    private let inboxOpens = Recorder<Void>()
    private let center: LeoToastCenter

    final class Recorder<Value> {
        var values: [Value] = []
    }

    init() {
        let clock = clock
        let announced = announced
        let opened = opened
        let inboxOpens = inboxOpens
        center = LeoToastCenter(
            uptime: { clock.now }, sleep: { try await clock.sleep($0) },
            announce: { announced.values.append($0) }, open: { opened.values.append($0) },
            openInbox: { inboxOpens.values.append(()) })
    }

    private func toast(_ name: String, kind: LeoToast.Kind = .finished) -> LeoToast {
        LeoToast(
            target: .agent(LeoAgentID(host: .local, name: name)), kind: kind, title: "\(name) · localhost", line: "Finished",
            postedAt: Date(timeIntervalSince1970: 0))
    }

    @Test func postAnnouncesExactlyOnce() async {
        center.post(toast("alpha"))
        await clock.advance(by: 1)
        #expect(announced.values == ["alpha · localhost, Finished"])
    }

    @Test func activateOpensTheTargetAndRemovesTheToast() {
        let item = toast("alpha")
        center.post(item)
        center.activate(item.id)
        #expect(opened.values == [item.target])
        #expect(center.visible.isEmpty)
    }

    @Test func aFinishedToastExpiresButANeedsInputToastStays() async {
        center.post(toast("done"))
        center.post(toast("waiting", kind: .needsInput))
        await clock.advance(by: 5.9)
        #expect(center.visible.count == 2)
        await clock.advance(by: 0.2)
        #expect(center.visible.map(\.kind) == [.needsInput])
        await clock.advance(by: 3600)
        #expect(center.visible.map(\.kind) == [.needsInput])
    }

    @Test func hoveringPausesTheTimer() async {
        let item = toast("alpha")
        center.post(item)
        await clock.advance(by: 4)
        center.setHovering(id: item.id, true)
        await clock.advance(by: 60)
        #expect(center.visible.count == 1)
        center.setHovering(id: item.id, false)
        await clock.advance(by: 1.9)
        #expect(center.visible.count == 1)
        await clock.advance(by: 0.2)
        #expect(center.visible.isEmpty)
    }

    @Test func focusingATargetDismissesItsToastEvenWhenItWaits() {
        let item = toast("alpha", kind: .needsInput)
        center.post(item)
        center.dismiss(target: item.target)
        #expect(center.visible.isEmpty)
    }

    @Test func theOverflowRowOpensTheInbox() {
        center.activateOverflow()
        #expect(inboxOpens.values.count == 1)
    }

    // MARK: Overlay host

    private func window() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        return window
    }

    /// `.hostOnly`: real AppKit layout in real windows.
    @Test(.hostOnly) func theColumnFollowsTheKeyLeoWindowAndStaysOutOfTheTerminalsWay() async throws {
        let first = window()
        let second = window()
        let other = window()
        let notifications = NotificationCenter()
        let host = LeoToastOverlayHost(
            center: center, isLeoWindow: { $0 === first || $0 === second }, fallbackWindow: { first }, notifications: notifications)
        host.start()
        defer { host.stop() }
        #expect(host.hostWindow === first)

        center.post(toast("alpha"))
        await clock.settle()
        first.contentView?.layoutSubtreeIfNeeded()
        let content = try #require(first.contentView)
        let overlay = try #require(content.subviews.last)
        #expect(!overlay.isHidden)
        // The column hugs the top-right corner and leaves the rest of the window to the terminal.
        #expect(overlay.frame.maxX <= content.bounds.maxX)
        #expect(overlay.frame.width < content.bounds.width / 2)
        #expect(overlay.frame.height < content.bounds.height / 2)

        notifications.post(name: NSWindow.didBecomeKeyNotification, object: second)
        await clock.settle()
        #expect(host.hostWindow === second)

        notifications.post(name: NSWindow.didBecomeKeyNotification, object: other)
        await clock.settle()
        #expect(host.hostWindow === second)
    }

    @Test(.hostOnly) func theColumnIsHiddenWhileThereAreNoToasts() async throws {
        let first = window()
        let host = LeoToastOverlayHost(
            center: center, isLeoWindow: { $0 === first }, fallbackWindow: { first }, notifications: NotificationCenter())
        host.start()
        defer { host.stop() }
        let overlay = try #require(first.contentView?.subviews.last)
        #expect(overlay.isHidden)
        center.post(toast("alpha"))
        await clock.settle()
        #expect(!overlay.isHidden)
        await clock.advance(by: 7)
        #expect(overlay.isHidden)
    }
}
