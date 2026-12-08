import AppKit
import LeoKit

/// A pill (the row standing for a hidden range, or a fold's pill on its
/// header row) to VoiceOver: a button child of the text view, over it,
/// whose press reveals the range (or asks the view's owner to).
@MainActor
final class LeoPillAccessibilityElement: NSAccessibilityElement {
    let hidden: LeoTextProjection.HiddenRange
    private weak var stack: LeoEditorViewStack?

    init(hidden: LeoTextProjection.HiddenRange, stack: LeoEditorViewStack) {
        self.hidden = hidden
        self.stack = stack
        super.init()
        setAccessibilityRole(.button)
        let label = hidden.presentation == .inline
            ? stack.inlinePresentation(of: hidden).buttonLabel : Self.label(lineCount: hidden.lines.count)
        setAccessibilityLabel(label)
        setAccessibilityHelp(hidden.placeholder)
        setAccessibilityParent(stack.textView)
    }

    /// "Show 12 lines".
    static func label(lineCount: Int) -> String {
        lineCount == 1 ? "Show 1 line" : "Show \(lineCount) lines"
    }

    override func accessibilityFrame() -> NSRect {
        stack?.screenFrame(ofPlaceholderFor: hidden) ?? .zero
    }

    override func accessibilityPerformPress() -> Bool {
        guard let stack, stack.projection.hiddenRanges.contains(hidden) else { return false }
        stack.revealHidden(touching: hidden.closedLines, reason: .pointer)
        return true
    }
}
