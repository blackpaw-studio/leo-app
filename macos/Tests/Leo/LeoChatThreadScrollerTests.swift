import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// With legacy scroll bars (a mouse attached, or "Show scroll bars: Always"),
/// the thread's vertical scroller takes its width out of the scroll view and
/// hides itself whenever the messages fit. If the messages laid out in
/// whatever width was left, showing the scroller would narrow them, and the
/// LazyVStack's height at the new width (partly an estimate) could make them
/// fit again, hiding the scroller, widening them, and so on every runloop
/// turn: the 100% CPU hang an unread all-blocks Markdown thread hit. So the
/// messages keep one width whether the scroller shows or not.
@MainActor struct LeoChatThreadScrollerTests {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let paneWidth: CGFloat = 470
    /// Taller than the fixture thread: it fits, and the scroller hides.
    private static let roomyHeight: CGFloat = 3000
    /// Shorter than the fixture thread: it overflows, and the scroller shows.
    private static let crampedHeight: CGFloat = 400

    private static func message(_ id: String, _ text: String, at offset: TimeInterval) -> LeoChatMessage {
        LeoChatMessage(id: id, agent: "alpha", direction: .outbound, kind: .text, text: text, ts: base.addingTimeInterval(offset))
    }

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { scrollViews(in: $0) }
    }

    /// A few passes of the main runloop, so SwiftUI's deferred transactions
    /// and AppKit's scroller tiling run as they do in the app.
    private static func settle() async {
        for _ in 0..<20 {
            await Task.yield()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    /// The code block's sideways scroll view fills its bubble, so its width
    /// is the width the message laid out in.
    private static func codeBlockWidth(in thread: NSScrollView) throws -> CGFloat {
        let document = try #require(thread.documentView)
        let codeBlock = try #require(scrollViews(in: document).first)
        return codeBlock.frame.width
    }

    @Test func aMessageKeepsItsWidthWhenTheLegacyScrollerAppears() async throws {
        let client = FakeChatClient()
        await client.enqueuePage([
            Self.message("fixture", LeoChatMarkdownFixture.allBlocks, at: 0),
            Self.message("follow-up", "That is everything in one message. Reply here if any block looks off.", at: 60),
        ])
        let model = LeoChatPaneModel(
            clients: [.local: client], recorder: FakeVoiceRecorder(),
            attachmentDirectory: FileManager.default.temporaryDirectory.appending(path: "leo-thread-scroller-\(UUID().uuidString)")
        )
        let view = NSHostingView(rootView: LeoChatThreadView(chat: model, scrollerStyle: .legacy))
        let roomy = NSSize(width: Self.paneWidth, height: Self.roomyHeight)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: roomy), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderBack(nil)
        defer { window.close() }
        view.frame = NSRect(origin: .zero, size: roomy)
        view.layoutSubtreeIfNeeded()
        let thread = try #require(Self.scrollViews(in: view).first)
        thread.scrollerStyle = .legacy
        await model.show(Self.alpha)
        await Self.settle()
        try #require(thread.verticalScroller?.isHidden ?? true, "the thread should fit at \(Self.roomyHeight) pt")
        let widthWithoutScroller = try Self.codeBlockWidth(in: thread)

        let cramped = NSSize(width: Self.paneWidth, height: Self.crampedHeight)
        window.setContentSize(cramped)
        view.frame = NSRect(origin: .zero, size: cramped)
        await Self.settle()
        try #require(thread.verticalScroller?.isHidden == false, "the thread should overflow at \(Self.crampedHeight) pt")

        #expect(try Self.codeBlockWidth(in: thread) == widthWithoutScroller)
    }
}
