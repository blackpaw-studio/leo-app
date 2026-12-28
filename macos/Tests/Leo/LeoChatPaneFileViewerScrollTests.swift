import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// Opening a file from the chat, or annotating an image, and coming back leaves a reader who had
/// scrolled up where they were, with the live terminal strip up the whole time:
/// the strip's inset must not follow the viewer, or the thread would move
/// under them (and a reader near the bottom would be re-pinned to it).
@MainActor struct LeoChatPaneFileViewerScrollTests {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let paneSize = NSSize(width: 470, height: 520)
    private static let scrolledUp: CGFloat = 100
    /// Layout may settle a fraction of a point apart from where a scroll left it.
    private static let scrollJitter: CGFloat = 1

    private static func scrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    private static func settle() async {
        for _ in 0..<20 {
            await Task.yield()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    /// What takes the thread's place.
    enum Cover: CaseIterable { case file, imageEditor }

    @Test(arguments: Cover.allCases)
    func openingAndClosingAFileKeepsAScrolledUpReadersPlace(_ cover: Cover) async throws {
        let client = FakeChatClient()
        await client.enqueuePage((0 ..< 20).map {
            LeoChatMessage(
                id: "m\($0)", agent: "alpha", direction: .outbound, kind: .text, text: "Message number \($0), long enough to take a line.",
                ts: Self.base.addingTimeInterval(Double($0) * 60))
        })
        let chat = LeoChatPaneModel(
            clients: [.local: client], recorder: FakeVoiceRecorder(),
            attachmentDirectory: FileManager.default.temporaryDirectory.appending(path: "leo-pane-viewer-\(UUID().uuidString)"))
        let session = LeoWindowSession(defaults: LeoInMemoryDefaults())
        let row = LeoAgentRow(host: .local, name: "alpha", template: nil, status: .running, activity: .idle, actionDetail: nil)
        let feed = LeoTerminalStripFeed(sleep: { _ in throw CancellationError() })
        await feed.run(agent: Self.alpha, read: { "● Working\ntmux status" })
        let strip = LeoChatStrip(kind: .strip, agent: Self.alpha, feed: feed, showTerminal: {}, hide: {}, reveal: {})
        let pane = LeoChatPane(row: row, chat: chat, session: session, viewer: session.chatViewer, close: {}, strip: strip, start: {})
        let host = NSHostingView(rootView: pane)
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: Self.paneSize), styleMask: .borderless, backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        host.frame = NSRect(origin: .zero, size: Self.paneSize)
        host.layoutSubtreeIfNeeded()
        await chat.show(Self.alpha)
        await Self.settle()
        let thread = try #require(Self.scrollView(in: host))
        let clip = thread.contentView
        clip.scroll(to: NSPoint(x: 0, y: clip.bounds.origin.y - Self.scrolledUp))
        thread.reflectScrolledClipView(clip)
        await Self.settle()
        let readerOffset = clip.bounds.origin.y

        let folder = FileManager.default.temporaryDirectory.appending(path: "leo-pane-viewer-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        switch cover {
        case .file: try await Self.openAndCloseFile(in: session, folder: folder)
        case .imageEditor: try await Self.openAndCancelEditor(in: session, chat: chat, folder: folder)
        }

        #expect(abs(clip.bounds.origin.y - readerOffset) <= Self.scrollJitter)
    }

    private static func openAndCloseFile(in session: LeoWindowSession, folder: URL) async throws {
        let file = folder.appending(path: "a.md")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("# A file".utf8).write(to: file)
        await session.chatViewer.open(
            LeoChatAttachment(id: "f1", filename: "a.md", mime: "text/markdown", bytes: 8), for: alpha, download: { file })
        try #require(session.chatViewer.document(for: alpha) != nil, "the file should be open")
        await settle()
        session.chatViewer.close()
        await settle()
    }

    private static func openAndCancelEditor(in session: LeoWindowSession, chat: LeoChatPaneModel, folder: URL) async throws {
        let image = try AnnotationFixture.image("a.png", in: folder)
        let document = LeoChatViewerDocument(attachmentID: "i1", filename: "a.png", url: image, body: .file(.image))
        session.chatViewer.chatOnScreenChanged(to: alpha)
        session.annotate(document, for: alpha, in: chat)
        for _ in 0..<100 where session.chatViewer.editor(for: alpha) == nil { await settle() }
        let editor = try #require(session.chatViewer.editor(for: alpha), "the editor should be open").model
        await settle()
        editor.cancel()
        await settle()
        try #require(session.chatViewer.editor(for: alpha) == nil)
    }
}
