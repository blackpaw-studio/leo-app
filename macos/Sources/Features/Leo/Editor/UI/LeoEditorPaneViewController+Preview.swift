import AppKit

/// Previews the model asks for (Go to Symbol, the search navigator): shown
/// in this tab's text view without moving its caret or editing its text.
extension LeoEditorPaneViewController {
    func applyPreview(_ request: LeoEditorPreviewRequest) {
        guard shownDocumentID != nil else { return }
        switch request {
        case .line(let line):
            if previewStart == nil { previewStart = textView.scrollPosition }
            textView.preview(line: line)
        case .end(let restoringScroll):
            textView.clearPreview()
            if restoringScroll, let previewStart { textView.restore(previewStart) }
            previewStart = nil
        case .strike(let ranges):
            textView.decorations.strike(ranges)
        }
    }
}
