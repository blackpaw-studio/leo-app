import AppKit
import Combine
import GhosttyKit
import LeoKit
import SwiftUI

/// What the Sign in sheet runs: a harness's own login command in a real terminal.
struct LeoSetupSignInRequest: Identifiable {
    let harness: LeoHarness
    /// Absolute path to the CLI, and the PATH it needs (a GUI app's own is short).
    let command: String
    let environment: [String: String]
    var id: LeoHarness { harness }
}

/// A sheet over the setup window with a Ghostty surface running the login
/// command. Done closes it, and so does the command ending; either way the
/// window re-checks the harness.
struct LeoSetupSignInSheet: View {
    let request: LeoSetupSignInRequest
    let makeSurface: (LeoSetupSignInRequest) -> Ghostty.SurfaceView?
    let done: () -> Void
    @StateObject private var session = LeoSetupSignInSession()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Sign in to \(request.harness.displayName)").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if session.hasEnded { Text("Finished").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(14)
            Divider()
            LeoSetupTerminalView(session: session) { makeSurface(request) }
                .frame(minHeight: 280)
                .accessibilityLabel("Terminal running \(request.harness.displayName) sign-in")
            Divider()
            HStack {
                Text("Finish signing in here, then choose Done.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: done)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Done signing in")
            }
            .padding(14)
        }
        .frame(width: 560, height: 420)
        .onChange(of: session.hasEnded) { ended in if ended { done() } }
        .background(
            // ⌘W and Esc reach the sheet even while the terminal holds focus.
            Button("Close", action: done).keyboardShortcut("w", modifiers: .command).opacity(0).accessibilityHidden(true)
        )
    }
}

@MainActor final class LeoSetupSignInSession: ObservableObject {
    @Published private(set) var hasEnded = false
    private var sink: AnyCancellable?
    private var closeToken: NSObjectProtocol?

    func watch(_ surface: Ghostty.SurfaceView) {
        sink = surface.$childExitedMessage.compactMap { $0 }.sink { [weak self] _ in self?.hasEnded = true }
        closeToken = NotificationCenter.default.addObserver(
            forName: Ghostty.Notification.ghosttyCloseSurface, object: surface, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.hasEnded = true } }
    }

    deinit { closeToken.map(NotificationCenter.default.removeObserver) }
}

private struct LeoSetupTerminalView: NSViewRepresentable {
    let session: LeoSetupSignInSession
    let make: () -> Ghostty.SurfaceView?

    func makeNSView(context: Context) -> NSView {
        guard let surface = make() else { return NSView() }
        session.watch(surface)
        DispatchQueue.main.async { surface.window?.makeFirstResponder(surface) }
        return surface
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

extension LeoSetupSignInRequest {
    /// A surface running the login command with the CLI's own PATH; nil when the app has no terminal.
    @MainActor static func makeSurface(app: ghostty_app_t?, request: LeoSetupSignInRequest) -> Ghostty.SurfaceView? {
        guard let app else { return nil }
        var configuration = Ghostty.SurfaceConfiguration()
        configuration.command = request.command
        configuration.environmentVariables = request.environment
        let view = Ghostty.SurfaceView(app, baseConfig: configuration)
        guard view.surface != nil else { return nil }
        view.isWindowVisible = true
        return view
    }
}
