import AppKit
import LeoKit

/// A pill (the row standing for a hidden range) to VoiceOver: a button
/// child of the text view, over the row, whose press reveals the range (or
/// asks the view's owner to), as the caret coming to rest on it does.
@MainActor
final class LeoPillAccessibilityElement: NSAccessibilityElement {
    let hidden: LeoTextProjection.HiddenRange
    private weak var stack: LeoEditorViewStack?

    init(hidden: LeoTextProjection.HiddenRange, stack: LeoEditorViewStack) {
        self.hidden = hidden
        self.stack = stack
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel(Self.label(lineCount: hidden.lines.count))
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
        stack.revealHidden(touching: hidden.lines.lowerBound...(hidden.lines.upperBound - 1), forEditing: false)
        return true
    }
}
