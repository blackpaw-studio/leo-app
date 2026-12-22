import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Turns section of the Compare menu as AppKit builds it.
@MainActor
struct LeoChangesTurnMenuTests {
    private func menu(_ rig: LeoTurnRig) -> (LeoChangesNavigatorViewController, NSMenu) {
        let navigator = LeoChangesNavigatorViewController(model: rig.model)
        return (navigator, navigator.makeScopeMenu(commits: [], branches: ["main"]))
    }

    /// AppKit takes an item's title from its attributed one, subtitle line included.
    private func name(_ item: NSMenuItem) -> String { item.title.components(separatedBy: "\n")[0] }

    private func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : name($0) } }

    private func item(_ title: String, in menu: NSMenu) -> NSMenuItem? { menu.items.first { name($0) == title } }

    @Test func theTurnsSitInTheirOwnSectionUnderTheScopes() async {
        let rig = LeoTurnRig(turns: [LeoTurnFixtures.turn(2, preview: "second", running: true), LeoTurnFixtures.turn(1, preview: "first")])
        await rig.open()

        let (_, built) = menu(rig)

        #expect(titles(built) == [
            "Compare", "All changes", "Uncommitted", "Commit", "Compare with\u{2026}", "-", "Turns", "second", "first", "-",
            "Hide Whitespace Changes", "Collapse Unchanged Lines",
        ])
        #expect(item("second", in: built)?.isEnabled == false)
        #expect(item("second", in: built)?.attributedTitle?.string.contains("Running") == true)
        #expect(item("first", in: built)?.isEnabled == true)
    }

    @Test func withoutTurnsThereIsNoSection() async {
        let rig = LeoTurnRig(turns: [], hasClient: false)
        await rig.open()

        let (_, built) = menu(rig)

        #expect(titles(built) == [
            "Compare", "All changes", "Uncommitted", "Commit", "Compare with\u{2026}", "-",
            "Hide Whitespace Changes", "Collapse Unchanged Lines",
        ])
    }

    @Test func choosingATurnShowsItAndMarksIt() async throws {
        let rig = LeoTurnRig()
        await rig.open()
        let (navigator, built) = menu(rig)
        let item = try #require(built.items.first { $0.representedObject is LeoTurnRange })

        built.performActionForItem(at: built.index(of: item))
        await leoWaitUntil { rig.model.scope == .turn(LeoTurnFixtures.range(2)) }
        await rig.model.settle()

        #expect(rig.model.scope == .turn(LeoTurnFixtures.range(2)))
        #expect(self.item(name(item), in: navigator.makeScopeMenu(commits: [], branches: []))?.state == .on)
    }
}
