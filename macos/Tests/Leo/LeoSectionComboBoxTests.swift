import AppKit
import SwiftUI
import Testing

@testable import Ghostty

/// The Section field commits what the box ends up showing, including an
/// autocompletion AppKit fills in after the last keystroke.
@MainActor
struct LeoSectionComboBoxTests {
    private final class Holder { var text = "" }

    private func coordinator(_ holder: Holder) -> LeoSectionComboBox.Coordinator {
        LeoSectionComboBox(
            text: Binding(get: { holder.text }, set: { holder.text = $0 }), suggestions: ["Incident"], placeholder: ""
        ).makeCoordinator()
    }

    @Test func endingEditingCommitsTheCompletedText() {
        let holder = Holder()
        let delegate: any NSComboBoxDelegate = coordinator(holder)
        let box = NSComboBox()
        // "Inc" was typed (and stored); Tab/Return accepted the completion "Incident".
        box.stringValue = "Inc"
        delegate.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: box))
        box.stringValue = "Incident"
        delegate.controlTextDidEndEditing?(Notification(name: NSControl.textDidEndEditingNotification, object: box))
        #expect(holder.text == "Incident")
    }
}
