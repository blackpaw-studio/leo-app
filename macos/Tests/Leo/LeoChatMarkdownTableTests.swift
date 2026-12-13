import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor @Suite struct LeoChatMarkdownTableTests {
    private func table(_ cell: String) -> LeoMarkdownTable {
        LeoMarkdownTable(
            alignments: [.leading, .leading],
            header: [[LeoMarkdownRun(text: "Name")], [LeoMarkdownRun(text: "Value")]],
            rows: [[[LeoMarkdownRun(text: cell)], [LeoMarkdownRun(text: "x")]]])
    }

    /// The table's size after exactly one layout pass: it must not need a second one to settle.
    private func size(of table: LeoMarkdownTable) -> CGSize {
        let host = NSHostingView(rootView: LeoChatMarkdownTable(table: table, isMine: false))
        host.frame = NSRect(x: 0, y: 0, width: 360, height: 600)
        let window = NSWindow(contentRect: host.frame, styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return host.fittingSize
    }

    private static let sentence = "A long sentence in one cell that has to wrap onto several lines instead of running off the edge of the bubble"

    /// A long cell wraps at the column cap, so its row grows taller and the table stays near that cap.
    @Test func aLongCellWrapsInsteadOfStretchingTheTable() {
        let short = size(of: table("short"))
        let long = size(of: table(Self.sentence))
        #expect(long.height > short.height * 1.5, "long \(long) vs short \(short)")
        #expect(long.width < 320 + 120, "the wide column is capped near 320 pt: \(long)")
    }

    /// Recycling a row (a lazy list does it constantly) must not change its height.
    @Test func aTableLaysOutTheSameEveryTime() {
        let first = size(of: table(Self.sentence))
        let again = size(of: table(Self.sentence))
        #expect(first == again)
    }
}
