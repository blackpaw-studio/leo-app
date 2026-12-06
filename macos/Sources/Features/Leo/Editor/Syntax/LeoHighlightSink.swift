import AppKit
import LeoSyntax

/// Where a highlighter writes its colours. Highlighting is presentation,
/// not content: the editor's sink draws spans as rendering attributes on the
/// layout manager, so the text storage (and with it undo, saving and the
/// shared buffer) never sees a colour.
protocol LeoHighlightSink {
    /// Back to the plain colour across `range`.
    func reset(_ range: NSRange)
    /// Colours `range` as `token`.
    func paint(_ range: NSRange, token: LeoSyntaxToken)
    /// The writes for `range` are done; redraw it.
    func commit(_ range: NSRange)
}

/// Writes spans as TextKit 2 rendering attributes (colour only: rendering
/// attributes can't change a font, so a bold token is drawn in its colour).
struct LeoRenderingAttributeSink: LeoHighlightSink {
    private weak var layoutManager: NSTextLayoutManager?
    /// Told to redraw when a pass commits.
    private weak var view: NSView?
    let theme: LeoSyntaxTheme

    init(layoutManager: NSTextLayoutManager?, view: NSView? = nil, theme: LeoSyntaxTheme) {
        self.layoutManager = layoutManager
        self.view = view
        self.theme = theme
    }

    func reset(_ range: NSRange) {
        guard let layoutManager, let textRange = textRange(for: range, in: layoutManager) else { return }
        layoutManager.removeRenderingAttribute(.foregroundColor, for: textRange)
    }

    func paint(_ range: NSRange, token: LeoSyntaxToken) {
        guard let layoutManager, let textRange = textRange(for: range, in: layoutManager) else { return }
        layoutManager.addRenderingAttribute(.foregroundColor, value: theme.color(for: token), for: textRange)
    }

    /// Find's match highlight: a background, independent of the syntax colour.
    func paintBackground(_ range: NSRange, color: NSColor) {
        guard let layoutManager, let textRange = textRange(for: range, in: layoutManager) else { return }
        layoutManager.addRenderingAttribute(.backgroundColor, value: color, for: textRange)
    }

    func clearBackground(_ range: NSRange) {
        guard let layoutManager, let textRange = textRange(for: range, in: layoutManager) else { return }
        layoutManager.removeRenderingAttribute(.backgroundColor, for: textRange)
    }

    /// Rendering attributes don't redraw text that is already on screen, and
    /// `invalidateRenderingAttributes` would clear what was just set. Marking
    /// the view dirty was not enough in the live window (colours stayed off
    /// until something else forced a draw), so the visible part is drawn now.
    func commit(_ range: NSRange) {
        guard let view else { return }
        view.needsDisplay = true
        view.displayIfNeeded()
    }

    /// `range` clamped to the document; nil when it is empty.
    private func textRange(for range: NSRange, in layoutManager: NSTextLayoutManager) -> NSTextRange? {
        guard range.length > 0, let content = layoutManager.textContentManager else { return nil }
        let document = layoutManager.documentRange
        guard let start = content.location(document.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length) else { return nil }
        return NSTextRange(location: start, end: end)
    }
}
