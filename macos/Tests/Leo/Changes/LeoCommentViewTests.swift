import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The views a comment is made of: what a key does in the box, what a card reads, what the bar offers.
@MainActor
struct LeoCommentViewTests {
    private func key(_ code: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    private func composer(_ kind: LeoCommentComposer.Kind = .new, text: String = "") -> LeoCommentComposer {
        LeoCommentComposer(id: UUID(), kind: kind, path: "a.swift", side: .new, line: 36, text: text, lineText: "x", contextBefore: [], contextAfter: [])
    }

    @Test func commandReturnAddsAndEscapeCancels() {
        let box = LeoCommentBoxView()
        box.configure(composer(), agent: "leo-app")
        var added = 0
        var cancelled = 0
        box.onSubmit = { added += 1 }
        box.onCancel = { cancelled += 1 }

        box.textView.keyDown(with: key(36, "\r", modifiers: .command))
        #expect(added == 1)
        // A plain Return is a new line, not an add.
        box.textView.keyDown(with: key(36, "\r"))
        #expect(added == 1)

        box.textView.cancelOperation(nil)
        #expect(cancelled == 1)
    }

    @Test func theBoxNamesItsLineAndAgentForVoiceOver() {
        let box = LeoCommentBoxView()
        box.configure(composer(), agent: "leo-app")
        #expect(box.accessibilityLabel() == "Comment on line 36, to leo-app")
        #expect(box.textView.accessibilityLabel() == "Comment text")
        #expect(box.addButton.accessibilityLabel() == "Add to Review")

        box.configure(composer(.editing(UUID()), text: "words"), agent: "leo-app")
        #expect(box.addButton.accessibilityLabel() == "Save")
        #expect(box.text == "words")
    }

    @Test func typingReachesTheModelAndKeepsTheCaretWhenItComesBack() {
        let box = LeoCommentBoxView()
        let open = composer()
        box.configure(open, agent: "a")
        var typed: [String] = []
        box.onChange = { typed.append($0) }

        box.textView.insertText("hello", replacementRange: NSRange(location: 0, length: 0))
        #expect(typed == ["hello"])
        let caret = box.textView.selectedRange()

        // The model publishes what was typed: configuring again with the same words doesn't reset the field.
        var echoed = open
        echoed.text = "hello"
        box.configure(echoed, agent: "a")
        #expect(box.textView.selectedRange() == caret)
    }

    @Test func aCardReadsPendingWithEditAndDelete() {
        let card = LeoCommentCardView()
        let comment = LeoReviewComment(path: "a.swift", side: .new, line: 12, lineText: "x", body: "Skip entries", state: .pending)
        card.configure(comment, isOutdated: false)
        var edited = 0
        var deleted = 0
        card.onEdit = { edited += 1 }
        card.onDelete = { deleted += 1 }

        card.editButton.performClick(nil)
        card.deleteButton.performClick(nil)

        #expect(edited == 1 && deleted == 1)
        #expect(card.accessibilityLabel() == "Pending comment on line 12: Skip entries")
        #expect(card.editButton.accessibilityLabel() == "Edit comment on line 12")
        card.configure(comment, isOutdated: true)
        #expect(card.accessibilityLabel() == "Pending comment on line 12, outdated: Skip entries")
    }

    @Test func aLongCardIsTallerThanAShortOne() {
        let short = LeoCommentCardView.height(for: "ok", width: 400)
        let long = LeoCommentCardView.height(for: String(repeating: "a long sentence that wraps ", count: 20), width: 400)
        #expect(long > short + 40)
        #expect(short >= LeoCommentCardView.chromeHeight)
    }

    @Test func theBarOffersSendOnCommandReturnOnlyWhileNoBoxIsOpen() {
        let bar = LeoReviewBarView()
        var model = LeoReviewBarModel(
            commentCount: 1, draftCount: 0, hasNote: false, agent: "alfred", offlineMachine: nil, status: .idle, isSendEnabled: true)
        bar.apply(model, note: "", agent: "alfred", hasOpenBox: false)
        #expect(bar.sendButton.keyEquivalent == "\r")
        #expect(bar.sendButton.keyEquivalentModifierMask == [.command])

        // An open box owns the shortcut: it adds.
        bar.apply(model, note: "", agent: "alfred", hasOpenBox: true)
        #expect(bar.sendButton.keyEquivalent.isEmpty)

        model = LeoReviewBarModel(
            commentCount: 1, draftCount: 0, hasNote: false, agent: "alfred", offlineMachine: nil, status: .queued, isSendEnabled: true)
        bar.apply(model, note: "", agent: "alfred", hasOpenBox: false)
        #expect(!bar.cancelQueueButton.isHidden)
        #expect(bar.statusLabel.stringValue.hasPrefix("Queued"))
    }

    @Test func theNoteFieldTakesAChangeFromOutsideWhileItIsBeingEdited() throws {
        let bar = LeoReviewBarView()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = bar
        let model = LeoReviewBarModel(
            commentCount: 1, draftCount: 0, hasNote: true, agent: "a", offlineMachine: nil, status: .sent(agent: "a"), isSendEnabled: false)
        var saved: [String] = []
        bar.onNote = { saved.append($0) }
        bar.apply(model, note: "old note", agent: "a", hasOpenBox: false)
        window.makeFirstResponder(bar.noteField)
        #expect(bar.noteField.currentEditor() != nil)

        // Send cleared the note while the field still had the caret.
        bar.apply(model, note: "", agent: "a", hasOpenBox: false)

        #expect(bar.noteField.stringValue.isEmpty)
        #expect((bar.noteField.currentEditor() as? NSTextView)?.string ?? "" == "")
        window.makeFirstResponder(bar.noteField)
        let editor = try #require(bar.noteField.currentEditor() as? NSTextView)
        editor.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(saved == ["x"], "the next keystroke starts from nothing")
    }
}
