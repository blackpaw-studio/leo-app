import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Side by side and inline each draw their own comment views: a switch hands the caret to the
/// replacement box and leaves the hidden mode with none.
extension LeoDiffViewCommentTests {
    private func inlineBox(_ rig: LeoDiffViewRig, _ id: UUID) -> LeoCommentBoxView? {
        rig.controller.inline.commentView(for: id) as? LeoCommentBoxView
    }

    @Test func switchingModeMovesTheCaretToTheReplacementBox() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig)))
        await waitForBox(rig, box.id)
        let sideBySide = try #require(shownBox(rig, box.id))
        await leoWaitUntil { rig.window.firstResponder === sideBySide.textView }
        try #require(rig.window.firstResponder === sideBySide.textView, "the box has the caret")

        rig.controller.setViewMode(.inline)
        rig.layOut()
        await leoWaitUntil { inlineBox(rig, box.id) != nil }
        let inline = try #require(inlineBox(rig, box.id))
        await leoWaitUntil { rig.window.firstResponder === inline.textView }
        #expect(rig.window.firstResponder === inline.textView, "inline: the replacement box has the caret")

        rig.controller.setViewMode(.sideBySide)
        rig.layOut()
        await leoWaitUntil { shownBox(rig, box.id).map { rig.window.firstResponder === $0.textView } == true }
        let back = try #require(shownBox(rig, box.id))
        #expect(rig.window.firstResponder === back.textView, "side by side again: its box has the caret")
    }

    @Test func aBoxThatDoesNotHaveTheCaretIsNotGivenIt() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig)))
        await waitForBox(rig, box.id)
        let shown = try #require(shownBox(rig, box.id))
        await leoWaitUntil { rig.window.firstResponder === shown.textView }
        rig.window.makeFirstResponder(nil)

        rig.controller.setViewMode(.inline)
        rig.layOut()
        await leoWaitUntil { inlineBox(rig, box.id) != nil }
        for _ in 0..<50 { await Task.yield() }
        let inline = try #require(inlineBox(rig, box.id))
        #expect(rig.window.firstResponder !== inline.textView, "a reviewer who was elsewhere is not pulled into the box")
    }

    @Test func theHiddenModesCommentViewsAreRemovedOnASwitch() async throws {
        let rig = await rig()
        defer { Task { await rig.close() } }
        let model: LeoChangesModel = rig.changes.model
        let box = try #require(model.openComposer(path: Self.path, side: .new, line: try firstAddedLine(rig)))
        await waitForBox(rig, box.id)
        func sideBySideViews() -> Int {
            rig.descendants().compactMap { $0 as? LeoCommentBoxView }
                .filter { $0.composerID == box.id && !$0.isDescendant(of: rig.controller.inline.view) }.count
        }
        try #require(sideBySideViews() == 1)

        rig.controller.setViewMode(.inline)
        rig.layOut()
        await leoWaitUntil { inlineBox(rig, box.id) != nil }
        #expect(sideBySideViews() == 0, "inline: side by side keeps no view of the box")

        rig.controller.setViewMode(.sideBySide)
        rig.layOut()
        await waitForBox(rig, box.id)
        #expect(inlineBox(rig, box.id) == nil, "side by side: the inline view keeps no view of the box")
        #expect(sideBySideViews() == 1)
    }
}

/// Layer colours are resolved when they are set: a colour that follows the appearance is set again
/// when the appearance changes.
@MainActor
struct LeoLayerColorAppearanceTests {
    private func resolved(_ color: NSColor, in name: NSAppearance.Name) -> CGColor? {
        var result: CGColor?
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance { result = color.cgColor }
        return result
    }

    private func allSubviews(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + allSubviews($0) } }

    /// Sets each appearance in turn on `view` and expects `layerColor` to be `color` as that appearance resolves it.
    private func expectFollowsAppearance(_ view: NSView, color: NSColor, layerColor: () -> CGColor?) throws {
        let light = try #require(resolved(color, in: .aqua))
        let dark = try #require(resolved(color, in: .darkAqua))
        try #require(light != dark, "the colour looks different in dark mode")
        view.appearance = NSAppearance(named: .aqua)
        #expect(layerColor() == light)
        view.appearance = NSAppearance(named: .darkAqua)
        #expect(layerColor() == dark, "dark mode")
        view.appearance = NSAppearance(named: .aqua)
        #expect(layerColor() == light, "light again")
    }

    @Test func theCommentAvatarFollowsTheAppearance() throws {
        let avatar = LeoCommentAvatarView(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
        try expectFollowsAppearance(avatar, color: .systemIndigo) { avatar.layer?.backgroundColor }
    }

    @Test func theNavigatorFooterDotFollowsTheAppearance() async throws {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.swift")])
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        let navigator = LeoChangesNavigatorViewController(model: rig.model)
        navigator.loadViewIfNeeded()
        let dot = try #require(allSubviews(navigator.view).first { $0.layer?.cornerRadius == 3.5 }, "the footer's dot")
        try expectFollowsAppearance(navigator.view, color: .systemOrange) { dot.layer?.backgroundColor }
    }
}
