import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// An edit of the file while the inline view shows it: the view keeps its
/// scroll position (both axes), and the hidden side-by-side view isn't worked.
@MainActor
struct LeoInlineDiffEditTests {
    private static func wide(_ lines: [String]) -> [String] {
        var lines = lines
        lines[0] += String(repeating: " wide", count: 80)
        return lines
    }

    @Test func anEditKeepsTheHorizontalScroll() async throws {
        let sleeper = LeoDebounceSleeper()
        let rig = LeoDiffViewRig { $0.sleep = sleeper.sleep }
        defer { Task { await rig.close() } }
        rig.controller.collapsesUnchanged = false
        rig.controller.show(LeoDiffFixtures.content(
            old: LeoDiffFixtures.text(Self.wide(LeoDiffFixtures.oldLines)), new: LeoDiffFixtures.text(Self.wide(LeoDiffFixtures.newLines))))
        rig.controller.setViewMode(.inline)
        rig.layOut()
        let inline = rig.controller.inline
        let side = try #require(inline.side)
        let clip = side.scrollView.contentView
        clip.scroll(to: NSPoint(x: 120, y: 0))
        side.scrollView.reflectScrolledClipView(clip)
        #expect(clip.bounds.minX == 120, "scrolled right")

        let new = try #require(rig.controller.newSide)
        new.buffer.setText("let typed = 1\n" + new.buffer.text)
        await leoWaitUntil { sleeper.pending == 1 }
        sleeper.fire()
        await rig.controller.settle()

        #expect(inline.document?.text.hasPrefix("let typed = 1\n") == true, "the edit reached the inline view")
        #expect(inline.side === side, "the view is kept, not rebuilt")
        #expect(side.scrollView.contentView.bounds.minX == 120, "after the edit")
    }

    @Test func theHiddenSideBySideViewIsLeftAloneUntilShownAgain() async throws {
        let sleeper = LeoDebounceSleeper()
        let rig = LeoDiffViewRig { $0.sleep = sleeper.sleep }
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.controller.setViewMode(.inline)
        rig.layOut()
        let newSide = try #require(rig.controller.newSide)
        // The old side's text doesn't change: laying it out again for the edit would change its projection
        // (a pad opens for the typed line). The new side's moves with the edit by itself, so it says nothing.
        let before = try #require(rig.controller.oldSide).stack.projection

        newSide.buffer.setText("let typed = 1\n" + newSide.buffer.text)
        await leoWaitUntil { sleeper.pending == 1 }
        sleeper.fire()
        await rig.controller.settle()
        #expect(rig.controller.inline.document?.text.hasPrefix("let typed = 1\n") == true)
        #expect(rig.controller.oldSide?.stack.projection == before, "the hidden old side wasn't laid out again")

        rig.controller.setViewMode(.sideBySide)
        rig.layOut()
        let layout = try #require(rig.controller.layout)
        #expect(layout.newStyles.style(ofLine: 0) == .added, "the layout is of the current text")
        #expect(newSide.stack.projection == layout.new, "back in view, laid out from the current text")
    }
}
