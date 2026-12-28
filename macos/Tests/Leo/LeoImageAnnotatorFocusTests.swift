import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// Where the keyboard goes as the image editor opens and closes in the chat
/// pane, and Escape from the caption. Serialized, and focus is checked as it
/// is given: SwiftUI's text fields share one field editor in the app, so a
/// field focused by another test takes it away again.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) final class LeoImageAnnotatorFocusTests {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")

    private final class KeyableWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        var focusedFields: [NSTextField] = []

        override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
            let isTaken = super.makeFirstResponder(responder)
            if isTaken, let field = responder as? NSTextField { focusedFields.append(field) }
            return isTaken
        }
    }

    private let folder = FileManager.default.temporaryDirectory.appending(path: "leo-annotator-focus-\(UUID().uuidString)")
    private let client = FakeChatClient()
    private let chat: LeoChatPaneModel
    private let session: LeoWindowSession
    private let window = makeWindow()

    init() {
        session = LeoWindowSession(window: window, defaults: LeoInMemoryDefaults())
        chat = LeoChatPaneModel(clients: [.local: client], recorder: FakeVoiceRecorder(), attachmentDirectory: folder)
    }

    private static func makeWindow() -> KeyableWindow {
        let window = KeyableWindow(
            contentRect: NSRect(x: -6000, y: -6000, width: 360, height: 520), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// The pane with the editor open on a small image.
    private func openEditor() async throws -> LeoImageAnnotatorModel {
        let row = LeoAgentRow(host: .local, name: "alpha", template: nil, status: .running, activity: .idle, actionDetail: nil)
        window.contentView = NSHostingView(
            rootView: LeoChatPane(row: row, chat: chat, session: session, viewer: session.chatViewer, close: {}, start: {}))
        window.orderBack(nil)
        // As when the user works in it. A window an earlier suite left key
        // would have the editor leave the caption alone.
        window.makeKey()
        session.chatViewer.chatOnScreenChanged(to: Self.alpha)
        await chat.show(Self.alpha)
        let image = try AnnotationFixture.image("a.png", in: folder)
        session.annotate(
            LeoChatViewerDocument(attachmentID: "i", filename: "a.png", url: image, body: .file(.image)), for: Self.alpha, in: chat)
        try await wait { self.window.firstResponder is LeoImageAnnotationOverlayView }
        return try #require(session.chatViewer.editorOnScreen).model
    }

    /// Lets SwiftUI and the decode run until `condition` holds, however busy
    /// the machine is. The suite's time limit ends one that never does.
    private func wait(until condition: () -> Bool) async throws {
        while !condition() { try await runOnce() }
    }

    private func runOnce() async throws {
        try Task.checkCancellation()
        await Task.yield()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }

    private func field(placeholder: String, in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable, field.placeholderString == placeholder { return field }
        return view.subviews.lazy.compactMap { self.field(placeholder: placeholder, in: $0) }.first
    }

    private func captionField() throws -> NSTextField {
        let content = try #require(window.contentView)
        return try #require(field(placeholder: "Caption (optional)", in: content))
    }

    /// Focuses `field` and lets the app finish that turn, as it does between
    /// a click and the next key. SwiftUI drops a key sent in the same turn.
    private func click(_ field: NSTextField) async throws {
        window.makeFirstResponder(field)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        try await runOnce()
    }

    @Test func theCanvasTakesTheKeysAndTheComposerGetsThemBack() async throws {
        defer { window.close() }
        let model = try await openEditor()
        model.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
        await model.addToMessage()
        try await wait { !self.window.focusedFields.isEmpty }
        #expect(session.chatViewer.editorOnScreen == nil)
        #expect(session.chatViewer.shown == nil)
    }

    @Test func escapeInTheCaptionAsksBeforeDroppingMarks() async throws {
        defer { window.close() }
        let model = try await openEditor()
        model.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
        let caption = try captionField()
        try await click(caption)
        try #require(window.firstResponder as? NSTextView).doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(model.isConfirmingDiscard)
        model.isConfirmingDiscard = false
    }

    /// The bar is off while it sends, which takes the keyboard away.
    @Test(arguments: [false, true])
    func aFailedSendGivesTheKeyboardBackToWhatHadIt(fromCaption: Bool) async throws {
        defer { window.close() }
        await client.failUploads("Check the connection.")
        let model = try await openEditor()
        model.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
        let caption = try captionField()
        if fromCaption {
            try await click(caption)
            try #require(window.firstResponder as? NSTextView).insertNewline(nil)
            window.focusedFields = []
        } else {
            await model.send(refusal: nil)
        }
        try await wait { if case .failed = model.phase { true } else { false } }
        if fromCaption {
            try await wait { self.window.focusedFields.last === caption }
        } else {
            try await wait { self.window.firstResponder is LeoImageAnnotationOverlayView }
        }
    }

    /// Escape has to reach the editor though the caption that had the keys is
    /// off, and what the cancelled send does later must not show.
    @Test func escapeStopsASendStartedFromTheCaption() async throws {
        defer { window.close() }
        await client.holdSends()
        let model = try await openEditor()
        model.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
        let caption = try captionField()
        try await click(caption)
        try #require(window.firstResponder as? NSTextView).insertNewline(nil)
        try await waitForHeldSend()
        try await wait { self.window.firstResponder is LeoImageAnnotationOverlayView }
        window.focusedFields = []
        window.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(model.phase == .editing)
        try await wait { self.window.focusedFields.last === caption }

        await client.releaseSend()
        try await wait { self.exportFolders.isEmpty }
        #expect(session.chatViewer.editorOnScreen?.model === model)
        #expect(model.phase == .editing)
        #expect(chat.notice == nil)
        #expect(!chat.isSending(Self.alpha))
    }

    /// A cancelled send deletes its own export, not the one added since.
    @Test func aCancelledSendsCleanupSparesALaterExport() async throws {
        defer { window.close() }
        await client.holdSends()
        let model = try await openEditor()
        model.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
        let sending = Task { await model.send(refusal: nil) }
        try await waitForHeldSend()
        model.cancel()
        await model.addToMessage()
        await client.releaseSend()
        await sending.value
        try await wait { self.exportFolders.count == 1 }
        let added = try #require(chat.draft(for: Self.alpha).files.first)
        #expect(FileManager.default.fileExists(atPath: added.url.path))
    }

    private func waitForHeldSend() async throws {
        while await client.sent.isEmpty { try await runOnce() }
    }

    private var exportFolders: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "annotated").path)) ?? []
    }

    @Test func aFailedSendLeavesTypingInAnotherWindowAlone() {
        let other = Self.makeWindow()
        #expect(!LeoImageAnnotatorView.canFocusText(in: window, keyWindow: other))
        #expect(LeoImageAnnotatorView.canFocusText(in: window, keyWindow: window))
    }

    @Test func removingAnImageBeingReEditedLeavesTheEditorItsOwnCopy() async throws {
        defer { window.close() }
        let first = try await openEditor()
        first.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
        await first.addToMessage()
        let file = try #require(chat.draft(for: Self.alpha).files.first)
        session.reopenAnnotated(file, for: Self.alpha, in: chat)
        chat.removeFile(file.id)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        try await wait { self.session.chatViewer.editorOnScreen != nil }
        let second = try #require(session.chatViewer.editorOnScreen).model
        #expect(FileManager.default.fileExists(atPath: second.source.url.path))
        await second.addToMessage()
        #expect(chat.draft(for: Self.alpha).files.count == 1)
    }
}
