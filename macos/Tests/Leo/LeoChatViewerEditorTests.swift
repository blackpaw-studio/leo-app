import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The image editor's place in a window: it stands in for the viewer, stays
/// with its agent, and gives way to where it was opened from.
@MainActor final class LeoChatViewerEditorTests {
    private static let a = LeoAgentID(host: .local, name: "a")
    private static let b = LeoAgentID(host: .local, name: "b")

    private let directory = FileManager.default.temporaryDirectory.appending(path: "leo-viewer-editor-\(UUID().uuidString)")
    private let outlet = LeoImageAnnotatorModelTests.Outlet()

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func viewer(opensImagesFullWindow: Bool = false) -> LeoChatViewerModel {
        let viewer = LeoChatViewerModel(opensImagesFullWindow: { opensImagesFullWindow }, openExternally: { _ in })
        viewer.chatOnScreenChanged(to: Self.a)
        return viewer
    }

    /// Shows the first of a message's two images.
    private func openImage(_ viewer: LeoChatViewerModel, fullWindow: Bool = false) async throws {
        let gallery = ["one", "two"].map { LeoChatAttachment(id: $0, filename: "\($0).png", mime: "image/png", bytes: 1) }
        let urls = try gallery.map { try AnnotationFixture.image($0.filename, in: directory) }
        await viewer.open(
            gallery[0], for: Self.a, fullWindow: fullWindow, gallery: gallery, download: { urls[0] },
            downloadGalleryItem: { $0.id == "one" ? urls[0] : urls[1] })
    }

    @discardableResult
    private func annotate(_ viewer: LeoChatViewerModel, boxes: Int = 1) async -> LeoImageAnnotatorModel {
        let model = outlet.model(boxes: boxes)
        await viewer.annotate(for: Self.a) { model }
        return model
    }

    // MARK: Staying with the agent

    @Test func marksWaitWithTheirAgentAndNoOtherAgentShowsThem() async {
        let viewer = viewer()
        let model = await annotate(viewer)
        #expect(viewer.editorOnScreen?.model === model)

        viewer.agentChanged(to: Self.b)
        viewer.chatOnScreenChanged(to: Self.b)
        #expect(viewer.editorOnScreen == nil)
        #expect(viewer.editor(for: Self.b) == nil)

        viewer.agentChanged(to: Self.a)
        viewer.chatOnScreenChanged(to: Self.a)
        #expect(viewer.editorOnScreen?.model === model)
        #expect(model.editing.annotation.marks.count == 1)
    }

    @Test func goingToTheTerminalHidesTheEditorAndComingBackRestoresIt() async {
        let viewer = viewer(opensImagesFullWindow: true)
        let model = await annotate(viewer)
        #expect(viewer.isFullWindow)
        viewer.close()
        viewer.chatOnScreenChanged(to: nil)
        #expect(!viewer.isFullWindow)
        viewer.chatOnScreenChanged(to: Self.a)
        #expect(viewer.editorOnScreen?.model === model)
        #expect(viewer.isFullWindow)
    }

    @Test func aSendThatFinishesWhileAnotherAgentIsOnScreenRemovesTheEditor() async {
        outlet.holdSends()
        let viewer = viewer()
        let model = await annotate(viewer)
        let send = Task { await model.send(refusal: nil) }
        while outlet.sent.isEmpty { await Task.yield() }
        viewer.agentChanged(to: Self.b)
        viewer.chatOnScreenChanged(to: Self.b)
        #expect(viewer.editor(for: Self.a) != nil)
        outlet.releaseSends()
        await send.value
        #expect(viewer.editor(for: Self.a) == nil)
    }

    @Test func leavingBeforeTheImageIsReadyOpensNoEditor() async {
        let viewer = viewer()
        let model = outlet.model()
        await viewer.annotate(for: Self.a) {
            viewer.agentChanged(to: Self.b)
            return model
        }
        #expect(viewer.editor(for: Self.a) == nil)
    }

    // MARK: Leaving

    @Test(arguments: [false, true])
    func cancelGoesBackToTheViewerItCameFrom(fullWindow: Bool) async throws {
        let viewer = viewer()
        try await openImage(viewer, fullWindow: fullWindow)
        let before = viewer.shown
        let model = await annotate(viewer, boxes: 0)
        #expect(viewer.isFullWindow == fullWindow)
        // Even after a visit to another agent, which closes a viewer.
        viewer.agentChanged(to: Self.b)
        viewer.chatOnScreenChanged(to: Self.b)
        viewer.agentChanged(to: Self.a)
        viewer.chatOnScreenChanged(to: Self.a)
        model.cancel()
        #expect(viewer.editorOnScreen == nil)
        #expect(viewer.shown == before)
        await viewer.step(1)
        #expect(viewer.shown?.document.attachmentID == "two")
    }

    @Test(arguments: [false, true])
    func cancelGoesBackToTheThreadWhenOpenedFromThere(fullWindow: Bool) async {
        let viewer = viewer(opensImagesFullWindow: fullWindow)
        let model = await annotate(viewer, boxes: 0)
        #expect(viewer.isFullWindow == fullWindow)
        model.cancel()
        #expect(viewer.editorOnScreen == nil)
        #expect(viewer.shown == nil)
        #expect(!viewer.isFullWindow)
    }

    @Test(arguments: [LeoImageAnnotatorModel.Action.send, .addToMessage])
    func finishingClosesTheViewerToo(_ action: LeoImageAnnotatorModel.Action) async throws {
        let viewer = viewer()
        try await openImage(viewer)
        let model = await annotate(viewer)
        if action == .send { await model.send(refusal: nil) } else { await model.addToMessage() }
        #expect(viewer.editorOnScreen == nil)
        #expect(viewer.shown == nil)
    }

    @Test func anotherImageCantReplaceAnOpenEditor() async {
        let viewer = viewer()
        let first = await annotate(viewer)
        await viewer.annotate(for: Self.a) { outlet.model() }
        #expect(viewer.editorOnScreen?.model === first)
    }

    // MARK: What the viewer does meanwhile

    @Test func theViewersOwnControlsAreOffWhileEditing() async throws {
        let viewer = viewer()
        try await openImage(viewer, fullWindow: true)
        #expect(viewer.galleryPosition != nil)
        await annotate(viewer)
        #expect(viewer.galleryPosition == nil)
        await viewer.step(1)
        viewer.exitFullWindow()
        #expect(viewer.editorOnScreen?.isFullWindow == true)
    }

    @Test func aPaneEditorCantBeExpanded() async throws {
        let viewer = viewer()
        try await openImage(viewer)
        await annotate(viewer)
        viewer.enterFullWindow()
        #expect(!viewer.isFullWindow)
        #expect(viewer.editorOnScreen != nil)
    }

    @Test func aFullWindowEditorHoldsOffCommandsThatFocusWhatItCovers() async {
        let session = LeoWindowSession(defaults: LeoInMemoryDefaults())
        session.selectedAgent = { Self.a }
        session.choose(.chat, for: Self.a)
        session.chatViewer.chatOnScreenChanged(to: Self.a)
        session.chatViewer.opensImagesFullWindow = { true }
        await annotate(session.chatViewer)
        let searches = session.searchFocusRequest
        session.requestSearchFocus()
        #expect(session.searchFocusRequest == searches)
        #expect(!LeoViewMenuActions.canMessage(in: session))
        #expect(session.chatViewer.editorOnScreen != nil)
    }
}
