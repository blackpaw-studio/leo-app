import AppKit

/// The replace preview's struck matches in one view (plan decision 6, mockup 04), drawn by a
/// `LeoStrikeOverlay` over the text: the text storage is never edited (no paragraph pass, no
/// undo, nothing to save) and nothing is laid out again. The ranges are planned on the text as
/// it was, so any edit of it clears them.
@MainActor
final class LeoEditorDecorations {
    /// The struck ranges, sorted and clamped to the text; empty once cleared.
    private(set) var struckRanges: [NSRange] = []

    private weak var textView: LeoEditorTextView?
    /// Installed on the first strike.
    private var overlay: LeoStrikeOverlay?

    init(textView: LeoEditorTextView) {
        self.textView = textView
        // The view owns its edit observer and this: they go together. Clearing only empties the
        // overlay (no layout query), so it is safe inside the edit's transaction.
        _ = textView.editObserver.observe { [weak self] _ in self?.clear() }
    }

    /// Strikes `ranges` (UTF-16, in the text as it is now), replacing what was struck before.
    /// Empty and out-of-text parts are dropped.
    func strike(_ ranges: [NSRange]) {
        let length = textView?.textLength ?? 0
        struckRanges = ranges.compactMap { range -> NSRange? in
            guard range.location >= 0, range.location < length else { return nil }
            let clamped = NSRange(location: range.location, length: min(range.length, length - range.location))
            return clamped.length > 0 ? clamped : nil
        }.sorted { $0.location < $1.location }
        if struckRanges.isEmpty {
            overlay?.ranges = []
        } else {
            installedOverlay()?.ranges = struckRanges
        }
    }

    /// Strikes nothing.
    func clear() {
        struckRanges = []
        overlay?.ranges = []
    }

    /// The struck parts in view (inside `rect`, if given), as the overlay draws them.
    func strikeBoxes(in rect: NSRect? = nil) -> [LeoStrikeBox] {
        overlay?.boxes(in: rect) ?? []
    }

    private func installedOverlay() -> LeoStrikeOverlay? {
        if let overlay { return overlay }
        guard let textView else { return nil }
        let made = LeoStrikeOverlay(frame: .zero)
        made.install(in: textView)
        overlay = made
        return made
    }
}
