import AppKit
import LeoKit

/// The view's projection: applying one, keeping the viewport anchored,
/// revealing hidden text the user reaches, and placing gap overlays.
extension LeoEditorViewStack {
    /// More separate changed ranges than this refresh as one span (fold-all
    /// changes thousands; one pass over the span is the spike's ~11 ms).
    static let maxSeparateRefreshes = 32
    /// Rounds of lay out and scroll a re-anchor makes: laying out around the
    /// anchor corrects the estimates above it, which moves it again.
    static let maxAnchorRounds = 4
    /// How close (points) a re-anchored line must come to where it was.
    static let anchorTolerance: CGFloat = 0.5

    var projection: LeoTextProjection { projectionDelegate.projection }
    var lineStyles: LeoLineStyles { projectionDelegate.lineStyles }

    /// Shows `projection` (and `lineStyles`, when given) in this view only.
    /// Only the lines that display differently are regenerated
    /// (`processEditing(.editedAttributes)`, then this stack's layout is
    /// invalidated), then the viewport is re-anchored on `anchorLine` (by
    /// default the top visible line) at the same height: without that,
    /// TextKit walks every skipped element to place the old top location
    /// (the spike's 18 s stall). No storage edit, no undo, no other view.
    ///
    /// While any view of the buffer composes with an input method, it waits
    /// (regenerating paragraphs under marked text disturbs it, as for a
    /// colour pass) and lands when the composition ends; `projection` is the
    /// one on screen until then.
    func apply(_ projection: LeoTextProjection, lineStyles: LeoLineStyles? = nil, anchorLine: Int? = nil) {
        let lineStyles = lineStyles ?? heldProjection?.lineStyles ?? self.lineStyles
        guard buffer?.hasMarkedText != true else {
            heldProjection = (projection, lineStyles)
            return
        }
        heldProjection = nil
        show(projection, lineStyles: lineStyles, anchorLine: anchorLine)
    }

    /// A composition may have ended: a projection that waited for it lands.
    func compositionMayHaveEnded() {
        guard let held = heldProjection, buffer?.hasMarkedText != true else { return }
        heldProjection = nil
        show(held.projection, lineStyles: held.lineStyles, anchorLine: nil)
    }

    private func show(_ projection: LeoTextProjection, lineStyles: LeoLineStyles, anchorLine: Int?) {
        let anchor = viewportAnchor(line: anchorLine)
        let changed = projectionDelegate.update(projection, lineStyles: lineStyles)
        textView?.leadingGap = projection.gapHeight(beforeLine: 0)
        if let buffer, !changed.isEmpty {
            let lines = changed.count > Self.maxSeparateRefreshes ? [changed[0].lowerBound..<changed[changed.count - 1].upperBound] : changed
            for range in lines { refresh(buffer.lineIndex.characterRange(ofLines: range)) }
            reanchor(anchor)
        }
        layoutOverlays()
    }

    /// The text is about to change: the projection moves with it (called by
    /// the buffer before any view gets the edit), and so does one waiting
    /// for a composition.
    func textWillChange(_ edit: LeoLineEdit, in lines: LeoLineIndex) {
        textView?.multiCursor?.textWillChange(edit)
        let leadingGap = projection.gapHeight(beforeLine: 0)
        projectionDelegate.textWillChange(edit, in: lines)
        heldProjection = heldProjection.map { ($0.projection.applying(edit, in: lines), $0.lineStyles.applying(edit, in: lines)) }
        guard projection.gapHeight(beforeLine: 0) != leadingGap else { return }
        // A gap moved on or off line 0 (the top inset): set once the edit has
        // finished, not while the storage is mid-edit.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            textView?.leadingGap = projection.gapHeight(beforeLine: 0)
        }
    }

    // MARK: - Reveal

    /// The user reached the hidden ranges touching `lines`. The owner is told;
    /// with no owner, they expand here. An edit (`forEditing`) never lands in
    /// hidden text: whatever the owner did, they are expanded before it.
    /// An edit's reveal lands at once, composition or not (an edit never
    /// goes into hidden text), and a projection waiting for a composition
    /// loses the range too.
    func revealHidden(touching lines: ClosedRange<Int>, forEditing: Bool) {
        let hidden = projection.hiddenRanges(intersecting: lines)
        guard !hidden.isEmpty else { return }
        if let onRevealHidden {
            hidden.forEach(onRevealHidden)
            guard forEditing else { return }
        }
        let revealed = projection.removingHidden(intersecting: lines)
        guard revealed != projection else { return }
        if forEditing {
            heldProjection = heldProjection.map { ($0.projection.removingHidden(intersecting: lines), $0.lineStyles) }
            show(revealed, lineStyles: lineStyles, anchorLine: lines.lowerBound)
        } else {
            apply(revealed, anchorLine: lines.lowerBound)
        }
    }

    // MARK: - Selection

    /// `range` kept out of the text this view hides. An end strictly inside
    /// a hidden range moves to its edge on the side of the other end, so a
    /// selection holds all of a hidden range or none of it. A caret, or a
    /// selection wholly inside one, goes to the start of its placeholder row.
    func snappedOutOfHiddenText(_ range: NSRange) -> NSRange {
        guard range.location != NSNotFound, let buffer, !projection.hiddenRanges.isEmpty else { return range }
        let index = buffer.lineIndex
        let lower = hiddenCharacters(strictlyContaining: range.location, in: index)
        let upper = range.length > 0 ? hiddenCharacters(strictlyContaining: NSMaxRange(range), in: index) : lower
        if let lower, range.length == 0 || lower == upper { return NSRange(location: lower.location, length: 0) }
        let start = lower.map(NSMaxRange) ?? range.location
        let end = upper?.location ?? NSMaxRange(range)
        return NSRange(location: start, length: max(end - start, 0))
    }

    /// The parts of `range` outside the text this view hides (what a find
    /// highlight may draw: hidden text shows only as its placeholder row).
    func visibleParts(of range: NSRange) -> [NSRange] {
        guard let buffer, !projection.hiddenRanges.isEmpty, range.location != NSNotFound, range.length > 0 else { return [range] }
        let index = buffer.lineIndex
        let lines = index.line(at: range.location)...index.line(at: NSMaxRange(range) - 1)
        var parts: [NSRange] = []
        var start = range.location
        for hidden in projection.hiddenRanges(intersecting: lines) {
            let characters = index.characterRange(ofLines: hidden.lines)
            let end = min(characters.location, NSMaxRange(range))
            if end > start { parts.append(NSRange(location: start, length: end - start)) }
            start = max(start, NSMaxRange(characters))
        }
        if start < NSMaxRange(range) { parts.append(NSRange(location: start, length: NSMaxRange(range) - start)) }
        return parts
    }

    /// The characters of the hidden range `offset` lies strictly inside.
    private func hiddenCharacters(strictlyContaining offset: Int, in index: LeoLineIndex) -> NSRange? {
        let hidden: LeoTextProjection.HiddenRange
        switch projection.role(ofLine: index.line(at: offset)) {
        case .visible: return nil
        case .placeholder(let range), .hidden(let range): hidden = range
        }
        let characters = index.characterRange(ofLines: hidden.lines)
        return offset > characters.location && offset < NSMaxRange(characters) ? characters : nil
    }

    // MARK: - Anchoring

    /// A line and where its text sits below the top of the visible rect.
    struct ViewportAnchor {
        let line: Int
        /// Nil when the line isn't laid out in view: it is only scrolled to.
        let offset: CGFloat?
    }

    /// `line` (nil: the top line in view) and where it sits in view, to
    /// scroll back to with `reanchor` after the text or projection moves.
    func viewportAnchor(line: Int?) -> ViewportAnchor? {
        guard let textView, let buffer else { return nil }
        let visible = textView.visibleRect
        if let line {
            let top = buffer.lineIndex.range(ofLine: line).flatMap { textTop(at: $0.lowerBound) }
            return ViewportAnchor(line: line, offset: top.flatMap { visible.minY...visible.maxY ~= $0 ? $0 - visible.minY : nil })
        }
        let origin = textView.textContainerOrigin
        guard let fragment = layoutManager.textLayoutFragment(for: CGPoint(x: origin.x, y: max(visible.minY - origin.y, 0))) else { return nil }
        let start = contentStorage.offset(from: contentStorage.documentRange.location, to: fragment.rangeInElement.location)
        let top = fragment.layoutFragmentFrame.minY + (fragment.textLineFragments.first?.typographicBounds.minY ?? 0) + origin.y
        return ViewportAnchor(line: buffer.lineIndex.line(at: start), offset: top - visible.minY)
    }

    /// Scrolls `anchor`'s line (or the placeholder now standing for it) back
    /// to where it was.
    func reanchor(_ anchor: ViewportAnchor?) {
        guard let anchor, let textView, let buffer else { return }
        var line = anchor.line
        if case .hidden(let range) = projection.role(ofLine: line) { line = range.lines.lowerBound }
        guard let start = buffer.lineIndex.range(ofLine: line)?.lowerBound else { return }
        textView.scrollRangeToVisible(NSRange(location: start, length: 0))
        guard let offset = anchor.offset else { return }
        for _ in 0..<Self.maxAnchorRounds {
            layoutManager.textViewportLayoutController.layoutViewport()
            guard let top = textTop(at: start) else { return }
            let target = max(top - offset, 0)
            if abs(textView.visibleRect.minY - target) <= Self.anchorTolerance { return }
            textView.scroll(NSPoint(x: textView.visibleRect.minX, y: target))
        }
    }

    /// The y of the first text line of the fragment at `offset`, in the text
    /// view's coordinates; nil if it isn't laid out.
    private func textTop(at offset: Int) -> CGFloat? {
        guard let textView, let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: offset),
              let fragment = layoutManager.textLayoutFragment(for: location) else { return nil }
        let inFragment = fragment.textLineFragments.first?.typographicBounds.minY ?? 0
        return fragment.layoutFragmentFrame.minY + inFragment + textView.textContainerOrigin.y
    }

    // MARK: - Accessibility

    /// The placeholder rows laid out in the viewport, as buttons VoiceOver
    /// can press (the same element for a range while it stays).
    func accessibilityPills() -> [LeoPillAccessibilityElement] {
        guard exposesPills else { return [] }
        let shown = hiddenRangesInViewport()
        pillElements = shown.map { hidden in
            pillElements.first { $0.hidden == hidden } ?? LeoPillAccessibilityElement(hidden: hidden, stack: self)
        }
        return pillElements
    }

    /// The hidden ranges whose placeholder row is in the viewport.
    private func hiddenRangesInViewport() -> [LeoTextProjection.HiddenRange] {
        guard let buffer, !projection.hiddenRanges.isEmpty, let viewport = viewportCharacterRange else { return [] }
        let index = buffer.lineIndex
        let rows = index.line(at: viewport.location)...index.line(at: NSMaxRange(viewport))
        return projection.hiddenRanges(intersecting: rows).filter { rows.contains($0.lines.lowerBound) }
    }

    /// The placeholder row standing for `hidden`, across the view, in screen
    /// coordinates; nil when it isn't laid out.
    func screenFrame(ofPlaceholderFor hidden: LeoTextProjection.HiddenRange) -> NSRect? {
        guard let textView, let window = textView.window, let buffer,
              let start = buffer.lineIndex.range(ofLine: hidden.lines.lowerBound)?.lowerBound,
              let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: start),
              let fragment = layoutManager.textLayoutFragment(for: location) else { return nil }
        let frame = fragment.layoutFragmentFrame
        let row = NSRect(x: 0, y: frame.minY + textView.textContainerOrigin.y, width: textView.bounds.width, height: frame.height)
        return window.convertToScreen(textView.convert(row, to: nil))
    }

    // MARK: - Overlays

    /// Puts `view` in the gap `id` (nil removes it). It is shown while that
    /// gap's line is in the viewport.
    func setOverlay(_ view: NSView?, forGap id: String) {
        overlays.removeValue(forKey: id)?.removeFromSuperview()
        guard let view, let textView else { return }
        let overlay = LeoGapOverlayView(gapID: id, content: view)
        overlay.isHidden = true
        textView.addSubview(overlay)
        overlays[id] = overlay
        layoutOverlays()
    }

    func overlayView(forGap id: String) -> LeoGapOverlayView? {
        overlays[id]
    }

    /// The overlays on screen, top to bottom.
    var shownOverlays: [LeoGapOverlayView] {
        overlays.values.filter { !$0.isHidden }.sorted { $0.frame.minY < $1.frame.minY }
    }

    /// Frames the overlays of gaps in the viewport and hides the rest
    /// (on layout and on every scroll).
    func layoutOverlays() {
        defer {
            onOverlaysLaidOut?()
            layoutObservers.values.forEach { $0() }
        }
        guard !overlays.isEmpty else { return }
        guard let textView, let buffer else {
            overlays.values.forEach { $0.isHidden = true }
            return
        }
        let frames = LeoGapOverlayPlacement(
            projection: projection, lineIndex: buffer.lineIndex, layoutManager: layoutManager,
            containerOrigin: textView.textContainerOrigin, width: textView.bounds.width
        ).frames()
        for (id, overlay) in overlays {
            guard let frame = frames[id] else {
                overlay.isHidden = true
                continue
            }
            if overlay.frame != frame { overlay.frame = frame }
            overlay.isHidden = false
        }
    }
}

extension LeoLineIndex {
    /// The characters of `lines`, line breaks included, clamped to the text.
    func characterRange(ofLines lines: Range<Int>) -> NSRange {
        let start = range(ofLine: lines.lowerBound)?.lowerBound ?? length
        let end = lines.upperBound > lines.lowerBound ? (range(ofLine: lines.upperBound - 1)?.upperBound ?? length) : start
        return NSRange(location: start, length: max(end - start, 0))
    }
}
