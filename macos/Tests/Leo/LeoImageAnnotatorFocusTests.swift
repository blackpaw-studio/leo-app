import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// Where the keyboard goes as the image editor opens and closes in the chat
/// pane, and Escape from the caption.
@MainActor final class LeoImageAnnotatorFocusTests {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")

    private final class KeyableWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    private let folder = FileManager.default.temporaryDirectory.appending(path: "leo-annotator-focus-\(UUID().uuidString)")
    private let session = LeoWindowSession(defaults: LeoInMemoryDefaults())
    private let window = KeyableWindow(
        contentRect: NSRect(x: -6000, y: -6000, width: 360, height: 520), styleMask: .borderless, backing: .buffered, defer: false)

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// The pane with the editor open on a small image.
    private func openEditor() async throws -> LeoImageAnnotatorModel {
        let chat = LeoChatPaneModel(clients: [.local: FakeChatClient()], recorder: FakeVoiceRecorder(), attachmentDirectory: folder)
        let row = LeoAgentRow(host: .local, name: "alpha", template: nil, status: .running, activity: .idle, actionDetail: nil)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: LeoChatPane(row: row, chat: chat, session: session, viewer: session.chatViewer, close: {}, start: {}))
        window.orderBack(nil)
        session.chatViewer.chatOnScreenChanged(to: Self.alpha)
        await chat.show(Self.alpha)
        let image = try AnnotationFixture.image("a.png", in: folder)
        session.annotate(
            LeoChatViewerDocument(attachmentID: "i", filename: "a.png", url: image, body: .file(.image)), for: Self.alpha, in: chat)
        try await wait { self.window.firstResponder is LeoImageAnnotationOverlayView }
        return try #require(session.chatViewer.editorOnScreen).model
    }

    /// Lets SwiftUI and the decode run until `condition` holds.
    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            await Task.yield()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        try #require(condition())
    }

    private var focusedField: NSTextField? {
        (window.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSTextField : nil }
    }

    private func field(placeholder: String, in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable, field.placeholderString == placeholder { return field }
        return view.subviews.lazy.compactMap { self.field(placeholder: placeholder, in: $0) }.first
    }

    @Test func theCanvasTakesTheKeysAndTheComposerGetsThemBack() async throws {
        defer { window.close() }
        let model = try await openEditor()
        model.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
        await model.addToMessage()
        try await wait { self.focusedField != nil }
        #expect(session.chatViewer.editorOnScreen == nil)
        #expect(session.chatViewer.shown == nil)
    }

    @Test func escapeInTheCaptionAsksBeforeDroppingMarks() async throws {
        defer { window.close() }
        let model = try await openEditor()
        model.edit { $0.adding(AnnotationFixture.boxShape, id: UUID()) }
        let content = try #require(window.contentView)
        let caption = try #require(field(placeholder: "Caption (optional)", in: content))
        window.makeFirstResponder(caption)
        try #require(window.firstResponder as? NSTextView).doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(model.isConfirmingDiscard)
        model.isConfirmingDiscard = false
    }
}
