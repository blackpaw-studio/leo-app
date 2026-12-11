import AppKit
import SwiftUI

/// A text field with a pull-down of suggestions that also takes free text: the
/// rule's Section, listing the host's sections but accepting a new name.
/// SwiftUI has no combo box, so this wraps `NSComboBox`.
struct LeoSectionComboBox: NSViewRepresentable {
    @Binding var text: String
    let suggestions: [String]
    let placeholder: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSComboBox {
        let box = NSComboBox()
        box.usesDataSource = false
        box.completes = true
        box.isEditable = true
        box.controlSize = .small
        box.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        box.delegate = context.coordinator
        box.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return box
    }

    func updateNSView(_ box: NSComboBox, context: Context) {
        context.coordinator.parent = self
        box.placeholderString = placeholder
        if box.objectValues as? [String] != suggestions {
            box.removeAllItems()
            box.addItems(withObjectValues: suggestions)
        }
        // Don't fight the user's caret: only write while the box isn't editing.
        if box.stringValue != text, box.currentEditor() == nil { box.stringValue = text }
    }

    final class Coordinator: NSObject, NSComboBoxDelegate {
        var parent: LeoSectionComboBox

        init(_ parent: LeoSectionComboBox) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let box = notification.object as? NSComboBox else { return }
            parent.text = box.stringValue
        }

        /// `completes` fills the suggestion in after the last keystroke's change
        /// notification, so Tab or Return would otherwise leave "Inc" stored.
        func controlTextDidEndEditing(_ notification: Notification) {
            guard let box = notification.object as? NSComboBox else { return }
            parent.text = box.stringValue
        }

        func comboBoxSelectionDidChange(_ notification: Notification) {
            guard let box = notification.object as? NSComboBox, box.indexOfSelectedItem >= 0,
                  let name = box.itemObjectValue(at: box.indexOfSelectedItem) as? String else { return }
            parent.text = name
        }
    }
}
