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
    @FocusState private var isCaptionFocused: Bool
    /// Whether the caption had the keyboard when the export or send began.
    @State private var captionHadFocus = false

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
            LeoAnnotatorFinishBar(
                model: model, refusal: refusal, isCaptionFocused: $isCaptionFocused,
                willFinish: { captionHadFocus = $0 })
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { model.escape() }
        .onAppear(perform: takeFocus)
        .onChange(of: session.chatFocusRequest) { _ in takeFocus() }
        .onChange(of: model.phase) { phase in
            // The canvas has the keys while busy, so Escape can stop it.
            if phase == .exporting { canvasFocusRequest += 1 } else if !model.isBusy { restoreFocus() }
        }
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

    /// After a failure or a cancel the keyboard goes back to the caption or the canvas,
    /// unless the user has put it somewhere else since.
    private func restoreFocus() {
        // The caption can take it only once this update has turned it on again.
        DispatchQueue.main.async {
            if let window = session.window, window.firstResponder !== window,
               !(window.firstResponder is LeoImageAnnotationOverlayView) { return }
            let canType = Self.canFocusText(in: session.window, keyWindow: NSApp.keyWindow)
            if captionHadFocus, canType { isCaptionFocused = true } else { canvasFocusRequest += 1 }
        }
    }

    /// SwiftUI's text fields share one field editor across windows, so
    /// focusing one here would stop typing in the window the user went to.
    static func canFocusText(in window: NSWindow?, keyWindow: NSWindow?) -> Bool {
        keyWindow == nil || keyWindow === window
    }

    /// The limits are checked again here: the file may have changed since it
    /// was opened, and a decode has to stay within them.
    private nonisolated static func load(_ url: URL) async -> Loaded {
        let isAnnotatable = await Task.detached(priority: .userInitiated) { ImageAnnotationSource.isAnnotatable(url) }.value
        guard isAnnotatable, let image = await ImageAnnotationSource.displayImage(url) else { return .unreadable }
        return .image(image)
    }
}
