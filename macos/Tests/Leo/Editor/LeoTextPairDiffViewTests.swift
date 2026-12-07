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
    @Test func readOnlyAndCloses() throws {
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
}
