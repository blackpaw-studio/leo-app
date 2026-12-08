import AppKit
import LeoKit

/// Replace All's and Replace in This File's edits of an open buffer (plan decision 8): one undo
/// step per buffer, tagged, so Undo Replace All can tell whether that step is still the one Undo
/// would take back.
extension LeoEditorBuffer {
    private static let replaceTagKeyName = "studio.blackpaw.leo.replace-all"

    /// Applies `edits` (ascending, non-overlapping UTF-16 ranges planned on exactly this text) as
    /// one undo step named `actionName`, tagged `tag`, inside every view's editing transaction. The
    /// buffer is left dirty; nothing is saved.
    func replaceUndoably(_ edits: [LeoReplaceEdit], actionName: String, tag: UUID) {
        guard !edits.isEmpty else { return }
        beginOwnUndoGroup()
        applyUndoably(edits.map { (NSRange($0.range), $0.replacement) }, actionName: actionName)
        // Tagged while the group is open: tagging (or naming) with no group open raises.
        if #available(macOS 15.0, *) {
            undoManager.setActionUserInfoValue(tag.uuidString, forKey: UndoManager.UserInfoKey(Self.replaceTagKeyName))
        }
        undoManager.endUndoGrouping()
        // Beginning a group outside one opens the event's automatic group around it: close that
        // too, so this step is the top-level one Undo takes back, tag and all, at once.
        if undoManager.groupsByEvent, undoManager.groupingLevel == 1 { undoManager.endUndoGrouping() }
    }

    /// Whether Undo would take back the step tagged `tag` next: it is the top of the undo stack
    /// and nothing is grouping past it. Before macOS 15 (no group user info) it falls back to the
    /// step's name and the text it left.
    func isUndoTop(_ tag: UUID, actionName: String, textAfter: String) -> Bool {
        guard undoManager.canUndo, undoManager.groupingLevel == 0, text == textAfter else { return false }
        if #available(macOS 15.0, *) {
            return undoManager.undoActionUserInfoValue(forKey: UndoManager.UserInfoKey(Self.replaceTagKeyName)) as? String == tag.uuidString
        }
        return undoManager.undoActionName == actionName
    }

    /// Replaces each range in one storage edit (last first, so earlier ranges stay valid) and
    /// registers the inverse, which registers this again when undone (redo).
    private func applyUndoably(_ edits: [(range: NSRange, text: String)], actionName: String) {
        breakUndoCoalescing()
        let storage = textStorage.mutableString
        var shift = 0
        let inverse = edits.map { edit -> (range: NSRange, text: String) in
            let length = (edit.text as NSString).length
            let replaced = (range: NSRange(location: edit.range.location + shift, length: length), text: storage.substring(with: edit.range))
            shift += length - edit.range.length
            return replaced
        }
        undoManager.registerUndo(withTarget: self) { buffer in
            MainActor.assumeIsolated { buffer.applyUndoably(inverse, actionName: actionName) }
        }
        undoManager.setActionName(actionName)
        let attributes = baseAttributes
        performEditing {
            for edit in edits.reversed() {
                textStorage.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.text, attributes: attributes))
            }
        }
    }
}
