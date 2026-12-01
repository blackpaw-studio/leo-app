import AppKit
import LeoKit
import SwiftUI

/// A titled, fixed-size window; Esc and ⌘W ask before they skip setup.
final class LeoSetupWindow: NSWindow {
    var confirmClose: (() -> Void)?

    override func cancelOperation(_ sender: Any?) { confirmClose?() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "w" {
            if attachedSheet != nil { return super.performKeyEquivalent(with: event) }
            confirmClose?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Owns the setup window: shows it, asks before closing it unfinished, and
/// hosts the Sign in sheet and the folder panel.
@MainActor final class LeoSetupWindowController: NSObject, NSWindowDelegate {
    let model: LeoSetupFlowModel
    private let window: LeoSetupWindow
    private let signInRequest: (LeoHarness) async -> LeoSetupSignInRequest?
    fileprivate let makeSurface: (LeoSetupSignInRequest) -> Ghostty.SurfaceView?
    private let onClosed: () -> Void
    fileprivate let bridge = LeoSetupHostBridge()

    var isVisible: Bool { window.isVisible }

    init(
        model: LeoSetupFlowModel, signInRequest: @escaping (LeoHarness) async -> LeoSetupSignInRequest?,
        makeSurface: @escaping (LeoSetupSignInRequest) -> Ghostty.SurfaceView?, onClosed: @escaping () -> Void
    ) {
        self.model = model
        self.signInRequest = signInRequest
        self.makeSurface = makeSurface
        self.onClosed = onClosed
        window = LeoSetupWindow(
            contentRect: NSRect(origin: .zero, size: LeoSetupRootView.size),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = "Set Up Leo"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.confirmClose = { [weak self] in self?.askBeforeClosing() }
        window.contentView = NSHostingView(rootView: LeoSetupHostView(controller: self))
        window.center()
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Task { await model.refreshHarnesses() }
    }

    /// Closes without asking: setup finished.
    func close() { window.close() }

    // MARK: sign in

    func openSignIn(_ harness: LeoHarness) {
        Task { @MainActor in
            guard let request = await signInRequest(harness) else { return }
            model.signIn = harness
            bridge.signIn = request
        }
    }

    func signInSheetClosed() {
        guard bridge.signIn != nil else { return }
        bridge.signIn = nil
        model.signIn = nil
        Task { await model.refreshHarnesses() }
    }

    // MARK: folder

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose the project folder for your first agent."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.model.chooseFolder(url) }
        }
    }

    // MARK: closing

    func askBeforeClosing() {
        guard !model.isRunning, window.attachedSheet == nil else { return }
        if model.isAwaitingDone { return model.doneTapped() }
        let alert = NSAlert()
        alert.messageText = "Skip setting up Leo?"
        alert.informativeText = model.outcome == nil
            ? "Nothing is written until you choose Create. You can run setup again from Help ▸ Set Up Leo…"
            : "Setup stopped partway. What was already written stays. You can run setup again from Help ▸ Set Up Leo…"
        alert.addButton(withTitle: "Skip Setup")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated { self?.model.skipConfirmed(); self?.window.close() }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if model.isFinished { return true }
        askBeforeClosing()
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard model.step == .harnesses else { return }
        Task { await model.refreshHarnesses() }
    }

    func windowWillClose(_ notification: Notification) {
        // The hosted view holds this controller, which holds the window: break the cycle.
        window.contentView = nil
        onClosed()
    }
}

/// Lets the SwiftUI host re-render when the controller's sheet request changes.
@MainActor final class LeoSetupHostBridge: ObservableObject {
    @Published var signIn: LeoSetupSignInRequest?
}

private struct LeoSetupHostView: View {
    let controller: LeoSetupWindowController
    @ObservedObject private var bridge: LeoSetupHostBridge

    init(controller: LeoSetupWindowController) {
        self.controller = controller
        bridge = controller.bridge
    }

    var body: some View {
        LeoSetupRootView(
            model: controller.model, requestSkip: { controller.askBeforeClosing() }, openSignIn: controller.openSignIn,
            chooseFolder: controller.chooseFolder
        )
        .sheet(item: Binding(get: { bridge.signIn }, set: { if $0 == nil { controller.signInSheetClosed() } })) { request in
            LeoSetupSignInSheet(request: request, makeSurface: controller.makeSurface, done: { controller.signInSheetClosed() })
        }
    }
}
