import Foundation

/// What one keystroke does at every caret.
public enum LeoMultiEditCommand: Equatable, Sendable {
    case insert(String)
    case deleteBackward
    case deleteForward
}

/// One replacement, in pre-edit coordinates.
public struct LeoMultiTextEdit: Equatable, Sendable {
    public var range: NSRange
    public var replacement: String

    public init(range: NSRange, replacement: String) {
        self.range = range
        self.replacement = replacement
    }
}

/// Edits sorted last-to-first, so applying them in order never shifts a later
/// edit's range, and the selection once they are all applied.
public struct LeoMultiEditBatch: Equatable, Sendable {
    public var edits: [LeoMultiTextEdit]
    public var selectionAfter: LeoMultiSelection
}

extension LeoMultiSelection {
    /// Applies `command` at every caret. Nil when nothing would change (every
    /// caret at the start of the text for deleteBackward, say).
    public func edit(_ command: LeoMultiEditCommand, in text: NSString) -> LeoMultiEditBatch? {
        var edits: [LeoMultiTextEdit] = []
        var landed: [LeoCaret] = []
        var delta = 0
        // Ascending pass: where each caret lands once every earlier edit is in.
        for caret in carets {
            guard let edit = Self.edit(for: caret, command, text) else {
                landed.append(LeoCaret(anchor: caret.anchor + delta, head: caret.head + delta))
                continue
            }
            if let previous = edits.last, edit.range.location < NSMaxRange(previous.range) {
                // Two carets reaching over the same text (one ends inside a
                // grapheme cluster): one edit covering both, one landing spot.
                let extra = max(NSMaxRange(edit.range) - NSMaxRange(previous.range), 0)
                edits[edits.count - 1].range.length += extra
                delta -= extra
                landed.append(landed[landed.count - 1])
                continue
            }
            let inserted = edit.replacement.utf16.count
            landed.append(LeoCaret(edit.range.location + delta + inserted))
            delta += inserted - edit.range.length
            edits.append(edit)
        }
        guard !edits.isEmpty else { return nil }
        return LeoMultiEditBatch(
            edits: edits.reversed(),
            selectionAfter: LeoMultiSelection(landed, primary: landed[primaryIndex])
        )
    }

    private static func edit(for caret: LeoCaret, _ command: LeoMultiEditCommand, _ text: NSString) -> LeoMultiTextEdit? {
        switch command {
        case let .insert(string):
            guard !(caret.isEmpty && string.isEmpty) else { return nil }
            return LeoMultiTextEdit(range: caret.range, replacement: string)
        case .deleteBackward:
            if !caret.isEmpty { return LeoMultiTextEdit(range: caret.range, replacement: "") }
            guard caret.head > 0 else { return nil }
            return LeoMultiTextEdit(range: Self.characterRange(at: caret.head - 1, in: text), replacement: "")
        case .deleteForward:
            if !caret.isEmpty { return LeoMultiTextEdit(range: caret.range, replacement: "") }
            guard caret.head < text.length else { return nil }
            return LeoMultiTextEdit(range: Self.characterRange(at: caret.head, in: text), replacement: "")
        }
    }

    /// The user-perceived character at `index`: a grapheme cluster, with CRLF
    /// as one (NSString splits it).
    private static func characterRange(at index: Int, in text: NSString) -> NSRange {
        let range = text.rangeOfComposedCharacterSequence(at: index)
        guard range.length == 1 else { return range }
        if text.character(at: range.location) == 0x0D, range.location + 1 < text.length, text.character(at: range.location + 1) == 0x0A {
            return NSRange(location: range.location, length: 2)
        }
        if text.character(at: range.location) == 0x0A, range.location > 0, text.character(at: range.location - 1) == 0x0D {
            return NSRange(location: range.location - 1, length: 2)
        }
        return range
    }
}
