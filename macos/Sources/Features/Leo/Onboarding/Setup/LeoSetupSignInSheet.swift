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
    let done: () -> Void
    @StateObject private var session: LeoSetupSignInSession

    init(request: LeoSetupSignInRequest, makeSurface: @escaping (LeoSetupSignInRequest) -> Ghostty.SurfaceView?, done: @escaping () -> Void) {
        self.request = request
        self.done = done
        _session = StateObject(wrappedValue: LeoSetupSignInSession(surface: makeSurface(request)))
    }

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
            terminal
            Divider()
            HStack {
                Text(session.surface == nil ? "Sign in there, then choose Done." : "Finish signing in here, then choose Done.")
                    .font(.caption).foregroundStyle(.secondary)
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

    @ViewBuilder private var terminal: some View {
        if let surface = session.surface {
            LeoSetupTerminalView(session: session, surface: surface)
                .frame(minHeight: 280)
                .accessibilityLabel("Terminal running \(request.harness.displayName) sign-in")
        } else {
            LeoSetupSignInFallback(command: request.command).frame(maxHeight: .infinity)
        }
    }
}

/// Shown when no terminal could be made: the command to run by hand.
struct LeoSetupSignInFallback: View {
    let command: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(LeoSetupSignInFallback.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(command)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .textBackgroundColor)))
                    .accessibilityLabel("Sign-in command: \(command)")
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
                .accessibilityLabel("Copy sign-in command")
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    static let message = "Couldn't open a terminal. Run this in Terminal instead:"
}

/// The login terminal and the signals that it ended. `cancel` lets go of the
/// surface, which ends the login process.
@MainActor final class LeoSetupSignInSession: ObservableObject {
    @Published private(set) var hasEnded = false
    @Published private(set) var surface: Ghostty.SurfaceView?
    private var sink: AnyCancellable?
    private var closeToken: NSObjectProtocol?

    init(surface: Ghostty.SurfaceView?) {
        self.surface = surface
        guard let surface else { return }
        sink = surface.$childExitedMessage.compactMap { $0 }.sink { [weak self] _ in self?.hasEnded = true }
        closeToken = NotificationCenter.default.addObserver(
            forName: Ghostty.Notification.ghosttyCloseSurface, object: surface, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.hasEnded = true } }
    }

    func cancel() {
        sink = nil
        if let closeToken { NotificationCenter.default.removeObserver(closeToken) }
        closeToken = nil
        surface?.removeFromSuperview()
        surface = nil
    }

    deinit { closeToken.map(NotificationCenter.default.removeObserver) }
}

private struct LeoSetupTerminalView: NSViewRepresentable {
    let session: LeoSetupSignInSession
    let surface: Ghostty.SurfaceView

    func makeCoordinator() -> Coordinator { Coordinator(session: session) }

    func makeNSView(context: Context) -> NSView {
        DispatchQueue.main.async { surface.window?.makeFirstResponder(surface) }
        return surface
    }

    func updateNSView(_ view: NSView, context: Context) {}

    /// The sheet closed: drop the surface and stop listening, so the login process ends.
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        view.removeFromSuperview()
        coordinator.session.cancel()
    }

    final class Coordinator {
        let session: LeoSetupSignInSession
        init(session: LeoSetupSignInSession) { self.session = session }
    }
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
