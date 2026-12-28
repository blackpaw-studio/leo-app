import LeoKit
import SwiftUI

/// The image editor, where the viewer was: tools above the image, finishing
/// below it. The same view fills the pane or the window.
struct LeoImageAnnotatorView: View {
    @ObservedObject var model: LeoImageAnnotatorModel
    /// Focus asked of the chat's composer comes here while the editor hides it.
    @ObservedObject var session: LeoWindowSession
    let refusal: () -> String?
    @State private var loaded: Loaded?
    @State private var canvasFocusRequest = 0

    private enum Loaded {
        case image(CGImage)
        case unreadable
    }

    var body: some View {
        VStack(spacing: 0) {
            LeoAnnotatorToolBar(model: model)
            Divider()
            canvas
            Divider()
            LeoAnnotatorFinishBar(model: model, refusal: refusal)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { model.escape() }
        .onAppear(perform: takeFocus)
        .onChange(of: session.chatFocusRequest) { _ in takeFocus() }
        // A question left up when its agent goes away isn't asked on return.
        .onDisappear { model.isConfirmingDiscard = false }
        .task(id: model.source.url) { loaded = await Self.load(model.source.url) }
        .alert("Discard your changes to this image?", isPresented: $model.isConfirmingDiscard) {
            Button("Discard", role: .destructive) { model.discard() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("The marks you drew will be lost.")
        }
    }

    private var canvas: some View {
        ZStack {
            Color(nsColor: .leoAnnotationCanvas)
            switch loaded {
            case .image(let image):
                LeoImageAnnotationCanvas(model: model, image: image, focusRequest: canvasFocusRequest)
            case .unreadable:
                Text(ImageAnnotationExporter.Failure.unreadable.localizedDescription).foregroundStyle(.secondary)
            case nil:
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private func takeFocus() {
        if session.takeChatFocusRequest() { canvasFocusRequest += 1 }
    }

    /// The limits are checked again here: the file may have changed since it
    /// was opened, and a decode has to stay within them.
    private nonisolated static func load(_ url: URL) async -> Loaded {
        let isAnnotatable = await Task.detached(priority: .userInitiated) { ImageAnnotationSource.isAnnotatable(url) }.value
        guard isAnnotatable, let image = await ImageAnnotationSource.displayImage(url) else { return .unreadable }
        return .image(image)
    }
}
