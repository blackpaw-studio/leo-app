#if DEBUG
import AppKit
import Foundation

/// The verbs every editor capture uses. They act on the key window's focused text view, the one
/// a key press would reach, through the same NSTextView entry points the keys call.
extension LeoEditorFixture {
    func registerBaseVerbs(open: @escaping @MainActor () async -> Bool) {
        register("open") { _ in await open() }
        register("scrollTo") { argument in
            guard let line = argument.flatMap(Int.init), line >= 1, let view = Self.focusedTextView(),
                  let range = Self.range(ofLine: line, in: view.string) else { return false }
            view.scrollRangeToVisible(range)
            return true
        }
        register("type") { argument in
            guard let text = argument, let view = Self.focusedTextView() else { return false }
            view.insertText(text, replacementRange: view.selectedRange())
            return true
        }
        register("undo") { _ in
            guard let manager = Self.focusedTextView()?.undoManager, manager.canUndo else { return false }
            manager.undo()
            return true
        }
        register("redo") { _ in
            guard let manager = Self.focusedTextView()?.undoManager, manager.canRedo else { return false }
            manager.redo()
            return true
        }
        register("select") { argument in
            guard let view = Self.focusedTextView(), let range = Self.selection(argument, in: view.string) else { return false }
            view.setSelectedRange(range)
            return true
        }
    }

    static func focusedTextView() -> NSTextView? {
        NSApp.keyWindow?.firstResponder as? NSTextView
    }

    /// `<line>:<col>[:<len>]` (1-based) as a range in `text`, clamped to its line; nil when malformed.
    static func selection(_ argument: String?, in text: String) -> NSRange? {
        let parts = (argument ?? "").split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard (2...3).contains(parts.count), let line = parts[0], let column = parts[1], line >= 1, column >= 1,
              let lineRange = range(ofLine: line, in: text) else { return nil }
        let length = parts.count == 3 ? parts[2] : 0
        guard let length, length >= 0 else { return nil }
        let start = min(lineRange.location + column - 1, lineRange.location + lineRange.length)
        return NSRange(location: start, length: min(length, (text as NSString).length - start))
    }

    /// The UTF-16 range of 1-based `line` in `text`, without its newline; nil past the last line.
    static func range(ofLine line: Int, in text: String) -> NSRange? {
        let string = text as NSString
        var location = 0
        var current = 1
        while current < line {
            let next = string.range(of: "\n", range: NSRange(location: location, length: string.length - location))
            guard next.location != NSNotFound else { return nil }
            location = next.location + 1
            current += 1
        }
        let end = string.range(of: "\n", range: NSRange(location: location, length: string.length - location))
        return NSRange(location: location, length: (end.location == NSNotFound ? string.length : end.location) - location)
    }
}
#endif
