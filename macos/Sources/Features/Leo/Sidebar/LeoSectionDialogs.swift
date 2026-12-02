import AppKit
import LeoKit

/// The section name prompt and the delete confirmation, as AppKit alerts
/// (sheets on the key window): a SwiftUI `.alert` in the sidebar's list is
/// unreliable (see the Settings sidebar), so confirmations stay in NSAlert.
@MainActor enum LeoSectionDialogs {
    /// Enables the prompt's default button only while the name is valid.
    private final class NameFieldDelegate: NSObject, NSTextFieldDelegate {
        weak var okButton: NSButton?

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            okButton?.isEnabled = LeoSidebarModel.isValidSectionName(field.stringValue)
        }
    }

    static let nameFieldWidth: CGFloat = 240

    /// The trimmed name the user entered, or nil when they cancelled.
    static func promptName(title: String, message: String, confirm: String, initial: String, in window: NSWindow?) async -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let ok = alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: initial)
        field.frame = NSRect(x: 0, y: 0, width: nameFieldWidth, height: 24)
        let delegate = NameFieldDelegate()
        delegate.okButton = ok
        field.delegate = delegate
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        ok.isEnabled = LeoSidebarModel.isValidSectionName(initial)
        let response = await run(alert, in: window)
        withExtendedLifetime(delegate) {}
        guard response == .alertFirstButtonReturn else { return nil }
        return field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True only when the user chose Delete.
    static func confirmDelete(section: String, agentCount: Int, in window: NSWindow?) async -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete the “\(section)” section?"
        alert.informativeText = agentCount == 1
            ? "Its agent goes back to the automatic groups. The agent itself isn’t affected."
            : "Its \(agentCount) agents go back to the automatic groups. The agents themselves aren’t affected."
        // The first button is the default (Return); Escape also picks Cancel.
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        return await run(alert, in: window) == .alertSecondButtonReturn
    }

    private static func run(_ alert: NSAlert, in window: NSWindow?) async -> NSApplication.ModalResponse {
        guard let window else { return alert.runModal() }
        return await alert.beginSheetModal(for: window)
    }
}
