import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Hide Whitespace with unsaved edits: git's hunks describe the file on disk,
/// so the view rebuilds them from the texts it shows.
@MainActor
struct LeoDiffViewWhitespaceTests {
    @Test func hideWhitespaceBandsFollowUnsavedEdits() async throws {
        let rig = LeoDiffViewRig()
        defer { Task { await rig.close() } }
        rig.controller.collapsesUnchanged = false
        await rig.changes.model.setHideWhitespace(true)
        // git's diff is of the saved file; the buffer has a line typed at the top since.
        let saved = LeoDiffFixtures.newLines
        let shown = ["let typed = 0"] + saved
        rig.controller.show(LeoDiffFixtures.content(
            hunks: LeoDiffFixtures.hunks(old: LeoDiffFixtures.old, new: LeoDiffFixtures.text(saved)),
            old: LeoDiffFixtures.old, shown: LeoDiffFixtures.text(shown)))
        rig.layOut()

        let styles = try #require(rig.controller.layout?.newStyles)
        #expect(styles.style(ofLine: 0) == .added, "the typed line is added")
        // "let ten…" was lines 9–11 when saved; the typed line moved it down one.
        for line in 10...12 { #expect(styles.style(ofLine: line) != nil, "line \(line) is changed") }
        #expect(styles.style(ofLine: 9) == nil, "line 9 is the unchanged value9")
    }
}
