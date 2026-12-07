import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Show Change (and later Show Agent's Version): a read-only inline diff of
/// two texts inside the tab, with Close (plan decision 9).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoTextPairDiffViewTests {
    @Test func readOnlyAndCloses() async throws {
        let content = LeoTextPairDiffViewController.Content(
            title: "Rocket\u{2019}s change to a.swift", oldText: "let a = 1\nlet b = 2\n", newText: "let a = 1\nlet b = 3\n",
            language: .swift, fileExtension: "swift"
        )
        let controller = LeoTextPairDiffViewController(content: content)
        var closes = 0
        controller.onClose = { closes += 1 }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentViewController = controller
        controller.view.layoutSubtreeIfNeeded()
        try await until("the diff is shown") { await MainActor.run { controller.state == .shown } }
        controller.view.layoutSubtreeIfNeeded()

        #expect(controller.titleText == "Rocket\u{2019}s change to a.swift")
        let document = try #require(controller.inline.document)
        #expect(document.lines.contains { $0.kind == .removed && document.text.contains("let b = 2") })
        #expect(document.lines.contains { $0.kind == .added && document.text.contains("let b = 3") })
        let side = try #require(controller.inline.side)
        #expect(!side.textView.isEditable)
        let shown = side.buffer.text
        side.textView.insertText("typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(side.buffer.text == shown)

        controller.closeButton.performClick(nil)

        #expect(closes == 1)
    }

    /// Show Change from the reload notice opens the view in the tab over the
    /// text; Close puts the text back.
    @Test func showChangeOpensInTabAndCloses() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(4)) { fixture in
            var lines = LeoReloadFixture.numbered(4)
            lines[1] = "agent 1\n"
            try await fixture.agentWrites(lines)
            var shown: LeoTextPairDiffViewController.Content?
            fixture.presenter.onShowChange = { shown = $0 }

            fixture.presenter.showChange()

            let content = try #require(shown)
            #expect(content.oldText == LeoReloadFixture.numbered(4).joined())
            #expect(content.newText == lines.joined())
            #expect(content.title == "Rocket\u{2019}s change to a.txt")
        }
    }

    /// The diff is worked out off the main actor: the view says it is
    /// loading meanwhile, and shows the diff once it arrives.
    @Test func diffArrivesAfterLoadingState() async throws {
        let (gate, open) = AsyncStream<Void>.makeStream()
        let calls = LeoCallCount()
        let controller = LeoTextPairDiffViewController(content: Self.content) { old, new in
            calls.increment()
            for await _ in gate { break }
            return LeoTextPairDiffViewController.defaultHunks(old, new)
        }
        let window = Self.window(showing: controller)
        defer { window.close() }

        try await until("the diff starts") { calls.value == 1 }
        #expect(controller.state == .loading)
        #expect(controller.messageText == "Loading change\u{2026}")
        #expect(controller.inline.document == nil)

        open.yield()
        try await until("the diff is shown") { await MainActor.run { controller.state == .shown } }
        controller.view.layoutSubtreeIfNeeded()
        #expect(controller.inline.document != nil)
    }

    /// A change already known to be past the diff cap shows "too large"
    /// without diffing the texts again.
    @Test func knownTooLargeSkipsTheDiff() throws {
        let calls = LeoCallCount()
        var content = Self.content
        content.isTooLarge = true
        let controller = LeoTextPairDiffViewController(content: content) { _, _ in
            calls.increment()
            return nil
        }
        let window = Self.window(showing: controller)
        defer { window.close() }

        #expect(controller.state == .tooLarge)
        #expect(controller.messageText == "This change is too large to show.")
        #expect(calls.value == 0)
    }

    /// Past the cap, the diff comes back empty-handed: "too large".
    @Test func diffPastCapShowsTooLarge() async throws {
        let controller = LeoTextPairDiffViewController(content: Self.content) { _, _ in nil }
        let window = Self.window(showing: controller)
        defer { window.close() }

        try await until("the diff settles") { await MainActor.run { controller.state != .loading } }
        #expect(controller.state == .tooLarge)
        #expect(controller.messageText == "This change is too large to show.")
    }

    /// Show Change after a reload whose diff was past the cap says so up
    /// front, so the pair view never diffs it.
    @Test func showChangeAfterTooLargeReloadIsKnownTooLarge() async throws {
        let count = LeoLineDiff.defaultMaxEditDistance / 2 + 50
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(count)) { fixture in
            try await fixture.agentWrites((0..<count).map { "agent \($0)\n" })
            var shown: LeoTextPairDiffViewController.Content?
            fixture.presenter.onShowChange = { shown = $0 }

            fixture.presenter.showChange()

            #expect(try #require(shown).isTooLarge)
        }
    }

    private static let content = LeoTextPairDiffViewController.Content(
        title: "a.txt", oldText: "a\nb\n", newText: "a\nB\n", language: .plainText, fileExtension: "txt"
    )

    private static func window(showing controller: NSViewController) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        controller.view.layoutSubtreeIfNeeded()
        return window
    }
}

/// Counts calls from any thread.
private final class LeoCallCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func increment() { lock.withLock { count += 1 } }
}
