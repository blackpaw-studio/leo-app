import AppKit

/// Editor ▸ Code Folding (engine M2, plan step 5): the commands act on the
/// text view's folds, and only while the text view has the keyboard.
extension LeoEditorPaneViewController {
    private var foldController: LeoFoldController? { textView.viewStack?.foldController }

    /// Whether Fold, Unfold, Fold All and Unfold All apply: the text has
    /// the keyboard (not the terminal, the header, or a preview).
    var canFold: Bool {
        contentHost.content == .text && foldController != nil && view.window?.firstResponder === textView
    }

    func foldAtCaret() async { await foldController?.foldAtCaret() }

    func unfoldAtCaret() { foldController?.unfoldAtCaret() }

    func foldAll() async { await foldController?.foldAll() }

    func unfoldAll() { foldController?.unfoldAll() }
}
