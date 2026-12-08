#if DEBUG
import AppKit

/// Folding verbs (engine M2, step 4): `fold:<line>` and `unfold:<line>`
/// (1-based, the innermost block holding the line), `foldAll`, `unfoldAll`.
/// They call the focused editor's fold controller, as the commands do.
extension LeoEditorFixture {
    func registerFoldVerbs() {
        register("fold") { argument in
            guard let line = Self.line(argument), let folds = Self.focusedFolds() else { return false }
            await folds.fold(at: line)
            return true
        }
        register("unfold") { argument in
            guard let line = Self.line(argument), let folds = Self.focusedFolds() else { return false }
            folds.unfold(at: line)
            return true
        }
        register("foldAll") { _ in
            guard let folds = Self.focusedFolds() else { return false }
            await folds.foldAll()
            return true
        }
        register("unfoldAll") { _ in
            guard let folds = Self.focusedFolds() else { return false }
            folds.unfoldAll()
            return true
        }
    }

    /// The focused editor tab's folds: the key window's, else the frontmost
    /// window's whose focus is an editor (another app may hold the keyboard).
    static func focusedFolds() -> LeoFoldController? {
        let windows = [NSApp.keyWindow].compactMap(\.self) + NSApp.orderedWindows
        return windows.lazy.compactMap { ($0.firstResponder as? LeoEditorTextView)?.viewStack?.foldController }.first
    }

    /// A 1-based line argument as a 0-based line; nil when malformed.
    private static func line(_ argument: String?) -> Int? {
        guard let line = argument.flatMap(Int.init), line >= 1 else { return nil }
        return line - 1
    }
}
#endif
