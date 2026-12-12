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

    /// The table's laid-out size once column widths have been measured.
    private func size(of table: LeoMarkdownTable) -> CGSize {
        let host = NSHostingView(rootView: LeoChatMarkdownTable(table: table, isMine: false))
        host.frame = NSRect(x: 0, y: 0, width: 360, height: 600)
        let window = NSWindow(contentRect: host.frame, styleMask: [], backing: .buffered, defer: true)
        window.contentView = host
        var previous = CGSize.zero
        for _ in 0..<20 {
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            let current = host.fittingSize
            if current == previous { break }
            previous = current
        }
        return previous
    }

    private static let sentence = "A long sentence in one cell that has to wrap onto several lines instead of running off the edge of the bubble"

    /// A long cell wraps at the column cap, so its row grows taller and the table stays near that cap.
    @Test func aLongCellWrapsInsteadOfStretchingTheTable() {
        let short = size(of: table("short"))
        let long = size(of: table(Self.sentence))
        #expect(long.height > short.height * 1.5, "long \(long) vs short \(short)")
        #expect(long.width < 320 + 120, "the wide column is capped near 320 pt: \(long)")
    }
}
