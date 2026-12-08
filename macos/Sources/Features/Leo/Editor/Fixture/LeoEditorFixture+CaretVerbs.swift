#if DEBUG
import AppKit
import LeoKit

/// Multi-cursor verbs (engine M2, step 8), on the focused editor's carets
/// through the same calls the keys and gestures make. Lines and columns are
/// 1-based. `cursor:<line>:<col>` adds a caret (⌥-click),
/// `column:<l1>:<c1>:<l2>:<c2>` selects a column (⌥-drag), `nextOccurrence`
/// (⌘D), `addAbove` / `addBelow` (⌃⇧↑/↓), `collapse` (Esc).
extension LeoEditorFixture {
    func registerCaretVerbs() {
        register("cursor") { argument in
            guard let carets = Self.focusedCarets(), let text = carets.textView?.string,
                  let range = Self.selection(argument, in: text) else { return false }
            carets.addCaret(at: range.location)
            return true
        }
        register("column") { argument in
            let parts = (argument ?? "").split(separator: ":").compactMap { Int($0) }
            guard parts.count == 4, parts.allSatisfy({ $0 >= 1 }), let carets = Self.focusedCarets() else { return false }
            carets.selectColumn(
                from: LeoColumnPoint(line: parts[0] - 1, column: parts[1] - 1),
                to: LeoColumnPoint(line: parts[2] - 1, column: parts[3] - 1)
            )
            return true
        }
        register("nextOccurrence") { _ in Self.withFocusedCarets { $0.selectNextOccurrence() } }
        register("addAbove") { _ in Self.withFocusedCarets { $0.addCaret(.above) } }
        register("addBelow") { _ in Self.withFocusedCarets { $0.addCaret(.below) } }
        register("collapse") { _ in Self.withFocusedCarets { $0.collapse() } }
    }

    /// The focused editor tab's carets: the key window's, else the frontmost
    /// window's whose focus is an editor (another app may hold the keyboard).
    static func focusedCarets() -> LeoMultiCursorController? {
        let windows = [NSApp.keyWindow].compactMap(\.self) + NSApp.orderedWindows
        return windows.lazy.compactMap { ($0.firstResponder as? LeoEditorTextView)?.multiCursor }.first
    }

    private static func withFocusedCarets(_ body: (LeoMultiCursorController) -> Void) -> Bool {
        guard let carets = focusedCarets() else { return false }
        body(carets)
        return true
    }
}
#endif
