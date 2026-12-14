import AppKit
import Combine
import SwiftUI

/// Keeps one toast column attached to the key Leo window. It is sized to its
/// content, so clicks outside the cards reach the terminal beneath, and it is
/// hidden while there are no toasts.
@MainActor final class LeoToastOverlayHost {
    static let trailingInset: CGFloat = 2
    static let topGap: CGFloat = 0

    private let center: LeoToastCenter
    private let isLeoWindow: (NSWindow) -> Bool
    private let fallbackWindow: () -> NSWindow?
    private let notifications: NotificationCenter
    private let overlay: NonDraggableHostingView<LeoToastStackView>
    private var keyObserver: NSObjectProtocol?
    private var subscription: AnyCancellable?
    private var constraints: [NSLayoutConstraint] = []

    init(
        center: LeoToastCenter, isLeoWindow: @escaping (NSWindow) -> Bool, fallbackWindow: @escaping () -> NSWindow?,
        notifications: NotificationCenter = .default
    ) {
        self.center = center
        self.isLeoWindow = isLeoWindow
        self.fallbackWindow = fallbackWindow
        self.notifications = notifications
        overlay = NonDraggableHostingView(rootView: LeoToastStackView(center: center))
        overlay.translatesAutoresizingMaskIntoConstraints = false
    }

    /// The window the column is in now.
    var hostWindow: NSWindow? { overlay.window }

    func start() {
        guard keyObserver == nil else { return }
        // Hop to the main actor asynchronously: nothing runs synchronously on a defaults or window notification.
        keyObserver = notifications.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: nil) { [weak self] note in
            guard let window = note.object as? NSWindow else { return }
            Task { @MainActor in self?.windowBecameKey(window) }
        }
        subscription = center.objectWillChange.sink { [weak self] in
            // Published before the value changes; read it on the next turn.
            Task { @MainActor in self?.syncVisibility() }
        }
        if let window = NSApp?.keyWindow, isLeoWindow(window) {
            attach(to: window)
        } else if let window = fallbackWindow() {
            attach(to: window)
        }
        syncVisibility()
    }

    func stop() {
        if let keyObserver { notifications.removeObserver(keyObserver) }
        keyObserver = nil
        subscription = nil
        detach()
    }

    func windowBecameKey(_ window: NSWindow) {
        guard isLeoWindow(window), window !== overlay.window else { return }
        attach(to: window)
    }

    private func attach(to window: NSWindow) {
        guard let content = window.contentView else { return }
        detach()
        content.addSubview(overlay)
        var layout = [
            overlay.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.trailingInset),
            overlay.widthAnchor.constraint(equalToConstant: LeoToastStackView.columnWidth),
        ]
        if let guide = window.contentLayoutGuide as? NSLayoutGuide {
            layout.append(overlay.topAnchor.constraint(equalTo: guide.topAnchor, constant: Self.topGap))
        } else {
            layout.append(overlay.topAnchor.constraint(equalTo: content.topAnchor, constant: Self.topGap))
        }
        constraints = layout
        NSLayoutConstraint.activate(layout)
        syncVisibility()
    }

    private func detach() {
        NSLayoutConstraint.deactivate(constraints)
        constraints = []
        overlay.removeFromSuperview()
    }

    private func syncVisibility() {
        overlay.isHidden = center.visible.isEmpty
    }
}

/// Whether a toast has a window to appear in.
enum LeoToastEligibility {
    static func canShowToast(keyWindowIsLeo: Bool, occlusionState: NSWindow.OcclusionState) -> Bool {
        keyWindowIsLeo && occlusionState.contains(.visible)
    }

    static func canShowToast(keyWindow: NSWindow?, isLeoWindow: (NSWindow) -> Bool) -> Bool {
        guard let keyWindow else { return false }
        return canShowToast(keyWindowIsLeo: isLeoWindow(keyWindow), occlusionState: keyWindow.occlusionState)
    }
}
