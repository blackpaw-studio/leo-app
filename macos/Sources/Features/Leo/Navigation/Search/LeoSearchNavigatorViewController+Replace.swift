import AppKit
import LeoKit

/// The Search navigator's half of Replace All (spec 04): the confirmation sheet with the
/// planner's counts, and the notice afterwards with Undo Replace All.
extension LeoSearchNavigatorViewController {
    /// The Replace All button (and the fixture's `replaceAll`): plans, then the sheet asks.
    func requestReplaceAll() {
        guard search.canReplaceAll, replace?.isBusy != true else { return }
        onReplaceAll?()
    }

    /// The sheet's Replace (and the fixture's `confirm`).
    func confirmReplaceAll() {
        replace?.run { replace in
            if case .refused? = await replace.confirm() { NSSound.beep() }
        }
    }

    /// The notice's Undo Replace All (and the fixture's `undoReplaceAll`).
    func undoReplaceAll() {
        replace?.run { _ = await $0.undoReplaceAll() }
    }

    // MARK: The sheet

    /// Shows the confirmation while one waits, and takes it down once it is answered elsewhere
    /// (the fixture confirms without a click).
    func syncConfirmationSheet() {
        let confirmation = replace?.confirmation
        if confirmation == nil, let alert = confirmationAlert {
            confirmationAlert = nil
            if let sheet = alert.window.sheetParent { sheet.endSheet(alert.window, returnCode: .cancel) }
            return
        }
        guard let confirmation, confirmationAlert == nil, let window = view.window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = confirmation.title
        alert.informativeText = confirmation.detail
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        confirmationAlert = alert
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, confirmationAlert === alert else { return }
            confirmationAlert = nil
            if response == .alertFirstButtonReturn {
                confirmReplaceAll()
            } else {
                replace?.cancel()
            }
        }
    }

    // MARK: The notice

    func reloadNotice() {
        let notice = replace?.notice
        noticeLabel.stringValue = notice?.lines.joined(separator: "\n") ?? ""
        noticeView.isHidden = notice == nil
        let isPlanning = notice?.isPlanning == true
        undoButton.isHidden = notice?.canUndo != true || isPlanning
        undoButton.isEnabled = replace?.isBusy != true
        // While planning, the notice's button stops it.
        dismissButton.title = isPlanning ? "Cancel" : "Dismiss"
    }

    func buildNotice() -> NSView {
        noticeLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        noticeLabel.textColor = .secondaryLabelColor
        noticeLabel.setAccessibilityLabel("Replace result")
        undoButton.target = self
        undoButton.action = #selector(undoClicked(_:))
        undoButton.controlSize = .small
        dismissButton.target = self
        dismissButton.action = #selector(dismissClicked(_:))
        dismissButton.controlSize = .small
        let buttons = NSStackView(views: [undoButton, dismissButton])
        buttons.orientation = .horizontal
        noticeView.addArrangedSubview(noticeLabel)
        noticeView.addArrangedSubview(buttons)
        noticeView.orientation = .vertical
        noticeView.alignment = .leading
        noticeView.spacing = 4
        noticeView.isHidden = true
        return noticeView
    }

    @objc private func undoClicked(_ sender: Any?) { undoReplaceAll() }

    @objc private func dismissClicked(_ sender: Any?) {
        if replace?.notice?.isPlanning == true {
            replace?.cancel()
        } else {
            replace?.dismissNotice()
        }
        reloadNow()
    }
}
