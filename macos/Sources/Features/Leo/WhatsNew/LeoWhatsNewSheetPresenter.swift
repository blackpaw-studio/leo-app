import AppKit
import SwiftUI

/// Shows the What's New sheet on the frontmost Leo window, waiting for one if
/// the app is still starting up.
@MainActor final class LeoWhatsNewSheetPresenter: LeoWhatsNewPresenting {
    private var sheet: NSWindow?
    private weak var parent: NSWindow?
    private var pending: LeoWhatsNewSheetModel?
    private var windowObservation: NSObjectProtocol?

    func present(_ model: LeoWhatsNewSheetModel) {
        guard sheet == nil else { return }
        if let window = TerminalController.preferredParent?.window {
            show(model, on: window)
        } else {
            wait(for: model)
        }
    }

    private func wait(for model: LeoWhatsNewSheetModel) {
        pending = model
        guard windowObservation == nil else { return }
        windowObservation = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.retry() }
        }
    }

    private func retry() {
        guard let model = pending, let window = TerminalController.preferredParent?.window else { return }
        stopWaiting()
        show(model, on: window)
    }

    private func stopWaiting() {
        pending = nil
        if let windowObservation { NotificationCenter.default.removeObserver(windowObservation) }
        windowObservation = nil
    }

    private func show(_ model: LeoWhatsNewSheetModel, on window: NSWindow) {
        let host = NSHostingController(rootView: LeoWhatsNewSheet(model: model, done: { [weak self] in self?.dismiss() }))
        let sheet = NSWindow(contentViewController: host)
        sheet.styleMask = [.titled]
        self.sheet = sheet
        parent = window
        window.beginSheet(sheet)
    }

    private func dismiss() {
        guard let sheet else { return }
        parent?.endSheet(sheet)
        self.sheet = nil
    }
}
