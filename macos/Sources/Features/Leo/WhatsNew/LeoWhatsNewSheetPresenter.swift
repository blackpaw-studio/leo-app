import AppKit
import SwiftUI

/// Shows the What's New sheet on the frontmost Leo window, waiting for one if
/// the app is still starting up. Its state follows the parent window: when the
/// window closes or the sheet ends, a later request can show it again.
@MainActor final class LeoWhatsNewSheetPresenter: LeoWhatsNewPresenting {
    private let parentWindow: @MainActor () -> NSWindow?
    private var sheet: NSWindow?
    private weak var parent: NSWindow?
    private var pending: LeoWhatsNewSheetModel?
    private var windowObservation: NSObjectProtocol?
    private var closeObservation: NSObjectProtocol?

    init(parentWindow: @escaping @MainActor () -> NSWindow? = { TerminalController.preferredParent?.window }) {
        self.parentWindow = parentWindow
    }

    func present(_ model: LeoWhatsNewSheetModel) {
        // A sheet that lost its parent without telling us must not block the next one.
        if let sheet, sheet.sheetParent == nil { clear() }
        guard sheet == nil else { return }
        if let window = parentWindow() {
            show(model, on: window)
        } else {
            wait(for: model)
        }
    }

    /// Ends the sheet (the Done button, or a quit). True when one was up.
    @discardableResult func dismiss() -> Bool {
        guard let sheet else { return false }
        parent?.endSheet(sheet)
        clear()
        return true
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
        guard let model = pending, let window = parentWindow() else { return }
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
        closeObservation = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.parentWillClose() }
        }
        window.beginSheet(sheet) { [weak self] _ in
            MainActor.assumeIsolated { if self?.sheet === sheet { self?.clear() } }
        }
    }

    private func parentWillClose() {
        if let sheet { parent?.endSheet(sheet) }
        clear()
    }

    private func clear() {
        sheet = nil
        parent = nil
        if let closeObservation { NotificationCenter.default.removeObserver(closeObservation) }
        closeObservation = nil
    }
}
