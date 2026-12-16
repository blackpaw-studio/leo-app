import AppKit
import Foundation
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

private let snapshotOutputDirectory = ProcessInfo.processInfo.environment["LEO_CHAT_STRIP_SNAPSHOTS"]
    .map { URL(fileURLWithPath: $0, isDirectory: true) }

/// Renders the chat's live terminal strip and its "Live" pill, on their own
/// and over a narrow chat, light and dark, to PNGs for a human to inspect.
/// Only runs with `LEO_CHAT_STRIP_SNAPSHOTS=<output dir>`.
@MainActor @Suite(.enabled(if: snapshotOutputDirectory != nil), .timeLimit(.minutes(2)))
struct LeoChatTerminalStripSnapshots {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")
    private static let narrowWidth: CGFloat = 400
    private static let chatHeight: CGFloat = 360
    private static let retinaScale = 2
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)

    private static let fiveRows = """
    ● Reading Sources/Features/Leo/Chat/LeoChatPane.swift
    ● Update(Sources/Features/Leo/Chat/LeoChatThreadView.swift)
      ⎿  Added 4 lines, removed 1 line
    ● Bash(swiftlint lint --strict)
      ⎿  Done linting! Found 0 violations, 0 serious in 1877 files.
    tmux status row
    """
    private static let twoRows = "● Thinking…\n  ⎿  Running tests\ntmux status row"
    private static let longRows = """
    ● Bash(DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty)
    ● Read(/Users/evan/.leo/state/worktrees/d-c08dc62ae6f1/macos/Sources/Features/Leo/Chat/LeoChatPane.swift)
    short
    tmux status row
    """

    private func feed(_ text: String) async -> LeoTerminalStripFeed {
        let feed = LeoTerminalStripFeed(sleep: { _ in throw CancellationError() })
        await feed.run(agent: Self.alpha, read: { text })
        return feed
    }

    private func strip(_ kind: LeoChatStrip.Kind, feed: LeoTerminalStripFeed) -> LeoChatStrip {
        LeoChatStrip(kind: kind, agent: Self.alpha, feed: feed, showTerminal: {}, hide: {}, reveal: {})
    }

    private func model(extraMessages: Int = 0) async -> LeoChatPaneModel {
        let client = FakeChatClient()
        let filler = (0 ..< extraMessages).map { index in
            LeoChatMessage(
                id: "f\(index)", agent: "alpha", direction: index.isMultiple(of: 2) ? .inbound : .outbound, kind: .text,
                text: "Filler message \(index) with enough words to be clearly readable behind the strip.",
                ts: Self.base.addingTimeInterval(Double(index - extraMessages) * 60))
        }
        await client.enqueuePage(filler + [
            LeoChatMessage(id: "1", agent: "alpha", direction: .inbound, kind: .text, text: "Can you tidy up the thread view?", ts: Self.base),
            LeoChatMessage(
                id: "2", agent: "alpha", direction: .outbound, kind: .text, text: "Done: the thread keeps clear of the strip now.",
                ts: Self.base.addingTimeInterval(60)),
        ])
        let model = LeoChatPaneModel(
            clients: [.local: client], recorder: FakeVoiceRecorder(),
            attachmentDirectory: FileManager.default.temporaryDirectory.appending(path: "leo-strip-snapshots-\(UUID().uuidString)")
        )
        await model.show(Self.alpha)
        return model
    }

    @Test func strip() async throws {
        let directory = try #require(snapshotOutputDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, text) in [("five-rows", Self.fiveRows), ("two-rows", Self.twoRows), ("long-rows", Self.longRows)] {
            let feed = await feed(text)
            let view = LeoChatStripOverlay(strip: strip(.strip, feed: feed))
                .frame(width: Self.narrowWidth, height: LeoChatTerminalStrip.inset, alignment: .top)
            try Self.write(view, named: name, to: directory)
        }
    }

    @Test func pill() async throws {
        let directory = try #require(snapshotOutputDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let view = LeoChatStripOverlay(strip: strip(.pill, feed: await feed("")))
            .frame(width: Self.narrowWidth, height: LeoChatLivePill.inset, alignment: .top)
        try Self.write(view, named: "pill", to: directory)
    }

    @Test func overANarrowChat() async throws {
        let directory = try #require(snapshotOutputDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = await model()
        let feed = await feed(Self.fiveRows)
        for (name, kind) in [("chat-with-strip", LeoChatStrip.Kind.strip), ("chat-with-pill", .pill)] {
            let strip = strip(kind, feed: feed)
            let view = ZStack {
                LeoChatThreadView(chat: model, topInset: strip.topInset)
                LeoChatStripOverlay(strip: strip).frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(width: Self.narrowWidth, height: Self.chatHeight)
            .background(Color(nsColor: .textBackgroundColor))
            try Self.write(view, named: name, to: directory)
        }
    }

    /// A long thread scrolled to the bottom: older messages sit under the strip and must not show through.
    @Test func overALongThread() async throws {
        let directory = try #require(snapshotOutputDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = await model(extraMessages: 30)
        let strip = strip(.strip, feed: await feed(Self.fiveRows))
        let view = ZStack {
            LeoChatThreadView(chat: model, topInset: strip.topInset)
            LeoChatStripOverlay(strip: strip).frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: Self.narrowWidth, height: Self.chatHeight)
        .background(Color(nsColor: .textBackgroundColor))
        try Self.write(view, named: "chat-long-thread", to: directory) { host in
            let thread = Self.scrollView(in: host)
            #expect(thread != nil, "the thread scrolls")
            guard let thread, let document = thread.documentView else { return }
            // The newest message sits at the bottom, with the content's own 12 pt padding and 1 pt of slack below it.
            #expect(thread.contentView.bounds.maxY >= document.frame.height - 13, "the long thread is pinned to its newest message")
        }
    }

    // MARK: Rendering

    private static func scrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    private static func write<V: View>(
        _ view: V, named name: String, to directory: URL, check: (NSView) -> Void = { _ in }
    ) throws {
        for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
            let size = host.fittingSize
            let window = NSWindow(
                contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentView = host
            window.orderBack(nil)
            host.frame = NSRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            check(host)
            let data = try #require(png(of: host))
            try data.write(to: directory.appending(path: "\(name)-\(mode).png"))
            window.close()
        }
    }

    private static func png(of view: NSView) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * retinaScale, pixelsHigh: Int(view.bounds.height) * retinaScale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
