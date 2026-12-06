import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// ⌘↩ and Esc as the window delivers them (key equivalents first, then the responder chain), not by
/// calling a view's keyDown: a box that is open owns ⌘↩ and the bar's Send takes it back when none is.
@MainActor
struct LeoReviewKeyPathTests {
    private typealias Rig = LeoChangesDiffHostTests.Rig

    private func key(_ code: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    /// What the window does with a key: key equivalents down the view tree, then the first responder's keyDown.
    private func deliver(_ event: NSEvent, to window: NSWindow) {
        if !window.performKeyEquivalent(with: event) { window.firstResponder?.keyDown(with: event) }
    }

    private func openRig() async throws -> (Rig, LeoChangesModel, Int) {
        let rig = try Rig()
        let model: LeoChangesModel = rig.changes.model
        await model.open()
        await leoWaitUntil { rig.host.shownPath == LeoChangesDiffHostTests.first }
        await rig.host.settle()
        let line = try #require(model.files.first?.diff.hunks.first?.lines.first { $0.kind == .added }?.newNumber)
        return (rig, model, line)
    }

    private func shownBox(_ rig: Rig, _ id: UUID) -> LeoCommentBoxView? {
        var found: [NSView] = [rig.host.view]
        var index = 0
        while index < found.count {
            found.append(contentsOf: found[index].subviews)
            index += 1
        }
        return found.compactMap { $0 as? LeoCommentBoxView }.first { $0.composerID == id && !$0.isHiddenOrHasHiddenAncestor }
    }

    @Test func commandReturnAddsInAnOpenBoxAndSendsWhenNoneIsOpen() async throws {
        let (rig, model, line) = try await openRig()
        let first = LeoChangesDiffHostTests.first
        _ = try #require(model.addComment(path: first, side: .new, line: line, body: "pending"))
        let box = try #require(model.openComposer(path: first, side: .new, line: line))
        await leoWaitUntil { shownBox(rig, box.id) != nil }
        let view = try #require(shownBox(rig, box.id))
        view.textView.insertText("a new one", replacementRange: NSRange(location: NSNotFound, length: 0))
        rig.window.makeFirstResponder(view.textView)
        await leoWaitUntil { rig.host.reviewBar.sendButton.keyEquivalent.isEmpty }

        deliver(key(36, "\r", modifiers: .command, in: rig.window), to: rig.window)

        #expect(model.draft.comments.map(\.state) == [.pending, .pending], "⌘↩ in the box added it")
        #expect(rig.changes.sentTexts.isEmpty, "and did not send the review")

        await leoWaitUntil { rig.host.reviewBar.sendButton.keyEquivalent == "\r" }
        deliver(key(36, "\r", modifiers: .command, in: rig.window), to: rig.window)
        await leoWaitUntil { !rig.changes.sentTexts.isEmpty }
        #expect(rig.changes.sentTexts.count == 1, "with no box open, ⌘↩ sends")
        await rig.close()
    }

    @Test func escapeInAnEmptyBoxClosesIt() async throws {
        let (rig, model, line) = try await openRig()
        let box = try #require(model.openComposer(path: LeoChangesDiffHostTests.first, side: .new, line: line))
        await leoWaitUntil { shownBox(rig, box.id) != nil }
        let view = try #require(shownBox(rig, box.id))
        rig.window.makeFirstResponder(view.textView)

        deliver(key(53, "\u{1b}", modifiers: [], in: rig.window), to: rig.window)
        await leoWaitUntil { model.composers.isEmpty }

        #expect(model.composers.isEmpty)
        await rig.close()
    }

    @Test func aDraftBoxOnAnotherFileDoesNotTakeCommandReturnFromSend() async throws {
        let (rig, model, line) = try await openRig()
        _ = try #require(model.addComment(path: LeoChangesDiffHostTests.first, side: .new, line: line, body: "pending"))
        // A draft left in the other file (restored after a relaunch, or typed in another tab).
        let secondLine = try #require(model.files.first { $0.path == LeoChangesDiffHostTests.second }?.diff.hunks.first?.lines.first { $0.kind == .added }?.newNumber)
        let other = try #require(model.openComposer(path: LeoChangesDiffHostTests.second, side: .new, line: secondLine))
        model.setComposerText(other.id, "elsewhere")
        // The bar hears about the change a turn later.
        for _ in 0..<200 { await Task.yield() }
        await leoWaitUntil { rig.host.reviewBar.sendButton.keyEquivalent == "\r" }

        #expect(rig.host.reviewBar.sendButton.keyEquivalent == "\r", "no box is open in the file shown")
        await rig.close()
    }
}
