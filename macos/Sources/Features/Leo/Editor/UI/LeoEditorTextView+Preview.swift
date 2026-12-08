import AppKit

/// Previewing a line without going there (Go to Symbol's ↑↓, plan decision
/// 12): the line is scrolled into view and banded, the caret stays put,
/// and the scroll the preview started from can be put back exactly. None
/// of it edits the text or invalidates its layout.
extension LeoEditorTextView {
    /// How far a restored top line may sit from where it was before the
    /// line, not the saved origin, decides (layout positions are sums of
    /// whole-point line heights in floats).
    private static let restoreTolerance: CGFloat = 0.5

    /// Where the view is scrolled: the clip view's origin, and the line at
    /// the top of the view with how far below the top edge its text starts.
    struct ScrollPosition: Equatable {
        let origin: NSPoint
        let topLine: Int?
        let topOffset: CGFloat?
    }

    /// The scroll as it is now, to `restore` later.
    var scrollPosition: ScrollPosition {
        let anchor = viewStack?.viewportAnchor(line: nil)
        return ScrollPosition(origin: visibleRect.origin, topLine: anchor?.line, topOffset: anchor?.offset)
    }

    /// Scrolls back to `position`: to its origin, unless laying out text
    /// since (a far preview replaces height estimates with real heights)
    /// moved its top line away from there; then to that line, at the same
    /// distance from the top edge.
    func restore(_ position: ScrollPosition) {
        scroll(position.origin)
        textLayoutManager?.textViewportLayoutController.layoutViewport()
        if let line = position.topLine, let offset = position.topOffset, let now = viewStack?.viewportAnchor(line: nil),
           now.line != line || abs((now.offset ?? .infinity) - offset) > Self.restoreTolerance {
            viewStack?.reanchor(LeoEditorViewStack.ViewportAnchor(line: line, offset: offset))
        }
        viewStack?.layoutOverlays()
    }

    /// Scrolls `line` (1-based, as `reveal`; clamped to the text) into
    /// view, centred unless it is in view already, and bands it until
    /// `clearPreview`. The caret and the selection never move.
    func preview(line: Int) {
        let index = lineIndex
        let target = min(max(line - 1, 0), max(index.lineCount - 1, 0))
        guard let start = index.range(ofLine: target)?.lowerBound else { return }
        scrollIntoView(offset: start)
        previewBand.show([target..<(target + 1)], fades: false)
    }

    /// Takes the preview band away; the scroll stays where it is.
    func clearPreview() {
        previewBandIfMade?.clear()
    }

    /// A band that holds until cleared, over this view's text, framed again
    /// on every overlay pass (layout and scroll) as the reload band is.
    func makePreviewBand() -> LeoReloadHighlightOverlay {
        let band = LeoReloadHighlightOverlay(clock: .live)
        band.install(in: self)
        // The view owns its stack and the band: they go together.
        _ = viewStack?.observeLayout { [weak band] in band?.layoutBands() }
        return band
    }

    /// Centres the line holding `offset` in view, unless it is wholly in
    /// view already. TextKit 2 estimates the height of text it hasn't laid
    /// out, and laying the target out shifts those estimates, so the check
    /// repeats after each scroll, a few rounds at most.
    private func scrollIntoView(offset: Int) {
        for _ in 0..<Self.maxRevealRounds {
            guard let frame = layoutFrame(of: NSRange(location: offset, length: 0)) else { return }
            let visible = visibleRect
            if visible.minY <= frame.minY, frame.maxY <= visible.maxY { return }
            scroll(NSPoint(x: visible.minX, y: max(frame.midY - visible.height / 2, 0)))
            textLayoutManager?.textViewportLayoutController.layoutViewport()
        }
    }
}
