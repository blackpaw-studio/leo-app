import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// A view of a buffer hosted the way the editor pane hosts it (gutter,
/// scroll view) in a window of its own, with probes for what TextKit 2 laid
/// out: the projection tests read layout, never pixels.
@MainActor
final class LeoProjectionTestRig {
    static let size = NSSize(width: 600, height: 400)

    let window: NSWindow
    let host: LeoEditorContentHostView
    let scrollView: NSScrollView
    let textView: LeoEditorTextView

    init(_ buffer: LeoEditorBuffer, size: NSSize = LeoProjectionTestRig.size) {
        (scrollView, textView) = buffer.makeViewStack()
        host = LeoEditorContentHostView(textScrollView: scrollView, textView: textView)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        // ARC owns it: the default would release it again on close.
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        layOut()
    }

    var stack: LeoEditorViewStack { textView.viewStack! }
    var buffer: LeoEditorBuffer { textView.buffer }
    var gutter: LeoEditorGutterView? { host.gutter }

    /// Lines `line 0` … `line <count - 1>`, no trailing newline.
    static func numbered(_ count: Int) -> String {
        (0..<count).map { "line \($0)" }.joined(separator: "\n")
    }

    func layOut() {
        host.layoutSubtreeIfNeeded()
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        textView.layoutSubtreeIfNeeded()
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    func start(ofLine line: Int) -> Int {
        buffer.lineIndex.range(ofLine: line)!.lowerBound
    }

    /// The fragments laid out over the visible text, top to bottom.
    var visibleFragments: [(line: Int, offset: Int, fragment: NSTextLayoutFragment)] {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager else { return [] }
        let document = layoutManager.documentRange.location
        let visible = textView.visibleRect
        let origin = textView.textContainerOrigin
        let topPoint = CGPoint(x: origin.x, y: max(visible.minY - origin.y, 0))
        let start = layoutManager.textLayoutFragment(for: topPoint)?.rangeInElement.location ?? document
        var result: [(Int, Int, NSTextLayoutFragment)] = []
        layoutManager.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            if fragment.layoutFragmentFrame.minY + origin.y >= visible.maxY { return false }
            let offset = content.offset(from: document, to: fragment.rangeInElement.location)
            result.append((buffer.lineIndex.line(at: offset), offset, fragment))
            return true
        }
        return result
    }

    /// The fragment holding the start of `line`, laid out.
    func fragment(ofLine line: Int) -> NSTextLayoutFragment? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let location = content.location(layoutManager.documentRange.location, offsetBy: start(ofLine: line)) else { return nil }
        layoutManager.ensureLayout(for: NSTextRange(location: location))
        return layoutManager.textLayoutFragment(for: location)
    }

    /// The y of `line`'s first text line, in the text view's coordinates.
    func textTop(ofLine line: Int) -> CGFloat? {
        guard let fragment = fragment(ofLine: line) else { return nil }
        let inFragment = fragment.textLineFragments.first?.typographicBounds.minY ?? 0
        return fragment.layoutFragmentFrame.minY + inFragment + textView.textContainerOrigin.y
    }

    /// The line at the top edge of the visible text.
    var topVisibleLine: Int? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager else { return nil }
        let origin = textView.textContainerOrigin
        let point = CGPoint(x: origin.x, y: textView.visibleRect.minY - origin.y + 1)
        guard let fragment = layoutManager.textLayoutFragment(for: point) else { return nil }
        return buffer.lineIndex.line(at: content.offset(from: layoutManager.documentRange.location, to: fragment.rangeInElement.location))
    }

    func scroll(toY y: CGFloat) {
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        layOut()
    }

    func caretLine() -> Int {
        buffer.lineIndex.line(at: textView.selectedRange().location)
    }

    /// The text each of this view's hidden ranges hides, line breaks included.
    var hiddenText: [String] {
        let text = buffer.textStorage.string as NSString
        return stack.projection.hiddenRanges.map { text.substring(with: buffer.lineIndex.characterRange(ofLines: $0.lines)) }
    }

    /// Selects `line` with its line break, as a triple-click does.
    func selectLine(_ line: Int) {
        textView.setSelectedRange(NSRange(location: start(ofLine: line), length: start(ofLine: line + 1) - start(ofLine: line)))
    }
}
