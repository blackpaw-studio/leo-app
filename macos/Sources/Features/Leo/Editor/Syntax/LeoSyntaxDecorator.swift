import AppKit
import LeoSyntax

/// Colours paragraphs from the span model: the editor's syntax highlighting,
/// as a paragraph decorator.
@MainActor
final class LeoSyntaxDecorator: LeoParagraphDecorator {
    private(set) var spans = LeoHighlightSpans()
    let theme: LeoSyntaxTheme

    init(theme: LeoSyntaxTheme) {
        self.theme = theme
    }

    func replace(in range: NSRange, with newSpans: [LeoColourSpan]) -> NSRange? {
        spans.replace(in: range, with: newSpans)
    }

    func applyEdit(range: NSRange, delta: Int) {
        spans.applyEdit(range: range, delta: delta)
    }

    /// Keeps colour for the painted `window` only.
    func prune(keeping window: NSRange) {
        spans.prune(keeping: window)
    }

    /// Keeps colour for the painted `windows` only (one per view).
    func prune(keeping windows: [NSRange]) {
        spans.prune(keeping: windows)
    }

    func removeAll() {
        spans.removeAll()
    }

    func decorates(_ range: NSRange) -> Bool {
        !spans.spans(in: range).isEmpty
    }

    func decorate(_ paragraph: NSMutableAttributedString, at range: NSRange) {
        for span in spans.spans(in: range) {
            let inside = NSIntersectionRange(span.range, range)
            guard inside.length > 0 else { continue }
            paragraph.addAttribute(
                .foregroundColor, value: theme.color(for: span.token),
                range: NSRange(location: inside.location - range.location, length: inside.length)
            )
        }
    }
}
