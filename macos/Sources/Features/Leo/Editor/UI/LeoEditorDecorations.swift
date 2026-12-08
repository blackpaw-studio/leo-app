import AppKit

/// The replace preview's struck matches in one view (plan decision 6, mockup
/// 04): a red tint with a strike through it, set as the view's TextKit 2
/// rendering attributes. Those only redraw: the text storage is never
/// edited (no paragraph pass, no undo, nothing to save) and nothing is laid
/// out again. The ranges are planned on the text as it was, so any edit of
/// it clears them.
///
/// Changing rendering attributes does not redraw text already on screen (a
/// tab shown again keeps drawing it unstruck), so every change marks the
/// view's fragment views for display.
@MainActor
final class LeoEditorDecorations {
    /// The rendering attributes a struck match gets.
    private static func strikeAttributes() -> [NSAttributedString.Key: Any] {
        [
            .strikethroughStyle: NSUnderlineStyle.single.rawValue,
            .strikethroughColor: NSColor.systemRed,
            .backgroundColor: NSColor.systemRed.withAlphaComponent(0.25),
        ]
    }

    /// The struck ranges, sorted and clamped to the text; empty once cleared.
    private(set) var struckRanges: [NSRange] = []

    private weak var textView: LeoEditorTextView?
    /// Whether the layout manager may still hold strike attributes.
    private var isRendered = false
    /// Bumped by every strike and clear: a removal put off until an edit's
    /// transaction is over is dropped if either came first.
    private var generation = 0

    init(textView: LeoEditorTextView) {
        self.textView = textView
        // The view owns its edit observer and this: they go together.
        _ = textView.editObserver.observe { [weak self] _ in self?.textDidEdit() }
    }

    /// Strikes `ranges` (UTF-16, in the text as it is now), replacing what
    /// was struck before. Empty and out-of-text parts are dropped.
    func strike(_ ranges: [NSRange]) {
        generation += 1
        let wasStruck = isRendered
        removeRendered()
        defer { if wasStruck || isRendered { redisplay() } }
        let length = textView?.textLength ?? 0
        struckRanges = ranges.compactMap { range -> NSRange? in
            guard range.location >= 0, range.location < length else { return nil }
            let clamped = NSRange(location: range.location, length: min(range.length, length - range.location))
            return clamped.length > 0 ? clamped : nil
        }.sorted { $0.location < $1.location }
        guard !struckRanges.isEmpty, let layoutManager = textView?.textLayoutManager,
              let content = layoutManager.textContentManager else { return }
        let document = layoutManager.documentRange.location
        for range in struckRanges {
            guard let start = content.location(document, offsetBy: range.location),
                  let end = content.location(start, offsetBy: range.length),
                  let textRange = NSTextRange(location: start, end: end) else { continue }
            for (key, value) in Self.strikeAttributes() {
                layoutManager.addRenderingAttribute(key, value: value, for: textRange)
            }
        }
        isRendered = true
    }

    /// Strikes nothing.
    func clear() {
        generation += 1
        struckRanges = []
        guard isRendered else { return }
        removeRendered()
        redisplay()
    }

    /// Draws the visible text again, rendering attributes as they are now.
    private func redisplay() {
        guard let textView else { return }
        Self.markNeedsDisplay(textView)
    }

    private static func markNeedsDisplay(_ view: NSView) {
        view.needsDisplay = true
        for subview in view.subviews { markNeedsDisplay(subview) }
    }

    /// The planned ranges no longer fit the text. Rendering attributes are
    /// not touched while the layout manager is inside the edit's transaction:
    /// they go once it is over.
    private func textDidEdit() {
        guard isRendered || !struckRanges.isEmpty else { return }
        struckRanges = []
        guard textView?.textLayoutManager?.textContentManager?.hasEditingTransaction == true else { return clear() }
        let pending = generation
        Task { [weak self] in
            guard let self, generation == pending else { return }
            clear()
        }
    }

    /// Takes the strike attributes off the whole text: after an edit the
    /// old ranges say nothing about where they ended up.
    private func removeRendered() {
        guard isRendered, let layoutManager = textView?.textLayoutManager else { return }
        for key in Self.strikeAttributes().keys {
            layoutManager.removeRenderingAttribute(key, for: layoutManager.documentRange)
        }
        isRendered = false
    }
}
