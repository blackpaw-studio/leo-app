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
    /// The projection this view means to show: one waiting for a
    /// composition to end, else the one on screen.
    var intendedProjection: LeoTextProjection { heldProjection?.projection ?? projection }

    /// Changes whenever `intendedProjection` is replaced.
    var intendedProjectionStamp: [Int] { [projectionDelegate.projectionRevision, heldRevision] }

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
        projectionShows += 1
        let anchor = viewportAnchor(line: anchorLine)
        let changed = projectionDelegate.update(projection, lineStyles: lineStyles)
        textView?.leadingGap = projection.gapHeight(beforeLine: 0)
        if let buffer, !changed.isEmpty {
            let lines = changed.count > Self.maxSeparateRefreshes ? [changed[0].lowerBound..<changed[changed.count - 1].upperBound] : changed
            for range in lines { refresh(buffer.lineIndex.characterRange(ofLines: range)) }
            if lines.first?.lowerBound == 0 { layOutFirstLine() }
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
        let shownBefore = intendedProjection
        projectionDelegate.textWillChange(edit, in: lines)
        if heldProjection != nil {
            heldProjection = heldProjection.map { ($0.projection.applying(edit, in: lines), $0.lineStyles.applying(edit, in: lines)) }
        }
        foldController?.textWillChange(edit, in: lines, shownBefore: shownBefore)
        guard projection.gapHeight(beforeLine: 0) != leadingGap else { return }
        // A gap moved on or off line 0 (the top inset): set once the edit has
        // finished, not while the storage is mid-edit.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            textView?.leadingGap = projection.gapHeight(beforeLine: 0)
        }
    }

    // MARK: - Reveal

    /// The user reached the hidden ranges touching `lines`, for `reason`. The
    /// owner is told; with no owner, they expand here. An edit never lands
    /// in hidden text: whatever the owner did, they are expanded before it.
    /// An edit's reveal lands at once, composition or not (an edit never
    /// goes into hidden text), and a projection waiting for a composition
    /// loses the range too.
    /// An edit at several places (a keystroke at many carets): the hidden ranges touching any of `lines`
    /// are revealed together, with one show and one re-anchor. Revealing them one by one shows the whole
    /// projection again for each.
    func revealHidden(touchingAny lines: [ClosedRange<Int>], reason: LeoRevealReason) {
        var seen = Set<Range<Int>>()
        let hidden = lines.flatMap { projection.hiddenRanges(intersecting: $0) }.filter { seen.insert($0.lines).inserted }
        guard hidden.count > 1 else {
            if let only = hidden.first { revealHidden(touching: only.closedLines, reason: reason) }
            return
        }
        let forEditing = reason == .edit
        let requests = hidden.map { LeoRevealRequest(hidden: $0, lines: $0.closedLines, reason: reason) }
        if let onRevealHiddenBatch {
            onRevealHiddenBatch(requests)
        } else if let onRevealHidden {
            requests.forEach(onRevealHidden)
        }
        guard forEditing || (onRevealHidden == nil && onRevealHiddenBatch == nil) else { return }
        let removed = hidden.map(\.closedLines)
        let revealed = projection.removingHidden(intersectingAny: removed)
        guard revealed != projection else { return }
        if forEditing {
            heldProjection = heldProjection.map { ($0.projection.removingHidden(intersectingAny: removed), $0.lineStyles) }
            // No anchor line: the line at the top of the view stays where it is.
            show(revealed, lineStyles: lineStyles, anchorLine: nil)
        } else {
            apply(revealed, anchorLine: nil)
        }
    }

    func revealHidden(touching lines: ClosedRange<Int>, reason: LeoRevealReason) {
        let hidden = projection.hiddenRanges(intersecting: lines)
        guard !hidden.isEmpty else { return }
        let forEditing = reason == .edit
        if let onRevealHidden {
            hidden.forEach { onRevealHidden(LeoRevealRequest(hidden: $0, lines: lines, reason: reason)) }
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
    /// selection wholly inside one, goes to the start of its placeholder row;
    /// inside an inline range (a fold, which has no row) it steps past the
    /// fold in the direction it came from `previous`: on to the line after
    /// it, or back to the end of its header.
    func snappedOutOfHiddenText(_ range: NSRange, from previous: NSRange? = nil) -> NSRange {
        guard range.location != NSNotFound, let buffer, !projection.hiddenRanges.isEmpty else { return range }
        let index = buffer.lineIndex
        let lower = hiddenText(holding: range.location, isEnd: false, in: index)
        let upper = range.length > 0 ? hiddenText(holding: NSMaxRange(range), isEnd: true, in: index) : lower
        if let lower, range.length == 0 || lower.characters == upper?.characters {
            guard lower.range.presentation == .inline else { return NSRange(location: lower.characters.location, length: 0) }
            return NSRange(location: caret(past: lower, from: previous?.location, in: index), length: 0)
        }
        let start = lower.map { NSMaxRange($0.characters) } ?? range.location
        let end = upper?.characters.location ?? NSMaxRange(range)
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

    /// A hidden range and its characters, line breaks included.
    private typealias HiddenText = (range: LeoTextProjection.HiddenRange, characters: NSRange)

    /// The hidden range a selection end at `offset` would cut into: one it
    /// lies strictly inside. An inline range has no row, so a start (or a
    /// caret) anywhere on its lines is inside it, its first line's start too.
    private func hiddenText(holding offset: Int, isEnd: Bool, in index: LeoLineIndex) -> HiddenText? {
        let hidden: LeoTextProjection.HiddenRange
        switch projection.role(ofLine: index.line(at: offset)) {
        case .visible: return nil
        case .placeholder(let range), .hidden(let range): hidden = range
        }
        let characters = index.characterRange(ofLines: hidden.lines)
        if hidden.presentation == .inline, !isEnd { return (hidden, characters) }
        return offset > characters.location && offset < NSMaxRange(characters) ? (hidden, characters) : nil
    }

    /// Where a caret inside inline range `fold` goes: the start of the line
    /// after it, unless it came from there or past it (or the fold runs to
    /// the end of the text), then the end of the fold's header.
    private func caret(past fold: HiddenText, from previous: Int?, in index: LeoLineIndex) -> Int {
        let after = NSMaxRange(fold.characters)
        let cameFromBelow = previous.map { $0 >= after } ?? false
        guard cameFromBelow || fold.range.lines.upperBound >= index.lineCount else { return after }
        return headerEnd(of: fold.range, in: index)
    }

    /// The end of the text of `fold`'s header line, before its line break.
    func headerEnd(of fold: LeoTextProjection.HiddenRange, in index: LeoLineIndex) -> Int {
        guard let host = index.range(ofLine: fold.rowLine), let text = buffer?.textStorage.mutableString else { return 0 }
        var end = host.upperBound
        for unit: unichar in [0x0A, 0x0D] where end > host.lowerBound && text.character(at: end - 1) == unit { end -= 1 }
        return end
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
        if case .hidden(let range) = projection.role(ofLine: line) { line = range.rowLine }
        guard let start = buffer.lineIndex.range(ofLine: line)?.lowerBound else { return }
        textView.scrollRangeToVisible(NSRange(location: start, length: 0))
        guard let offset = anchor.offset else { return }
        layOutScreen(from: start)
        for _ in 0..<Self.maxAnchorRounds {
            layoutManager.textViewportLayoutController.layoutViewport()
            guard let top = textTop(at: start) else { return }
            let target = max(top - offset, 0)
            if abs(textView.visibleRect.minY - target) <= Self.anchorTolerance { return }
            textView.scroll(NSPoint(x: textView.visibleRect.minX, y: target))
        }
    }

    /// Lays out the first line again (one fragment). When a refresh drops its
    /// layout, the view's next layout pass re-estimates everything above the
    /// viewport and the re-anchored text slides (by dozens of lines after a
    /// fold-all); with it laid out, it stays.
    private func layOutFirstLine() {
        let document = contentStorage.documentRange
        guard let end = buffer?.lineIndex.range(ofLine: 0)?.upperBound,
              let location = contentStorage.location(document.location, offsetBy: end),
              let firstLine = NSTextRange(location: document.location, end: location) else { return }
        layoutManager.ensureLayout(for: firstLine)
    }

    /// Lays out one screen of text from `offset` down, and no more. After a
    /// projection hides much of the text, TextKit's estimate of the height
    /// below the viewport can fall short of a screen, which stops the view
    /// scrolling the line at `offset` to the top; laid-out text counts at its
    /// real height.
    private func layOutScreen(from offset: Int) {
        guard let textView, let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: offset) else { return }
        let height = textView.visibleRect.height
        var top: CGFloat?
        layoutManager.enumerateTextLayoutFragments(from: location, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            let first = top ?? frame.minY
            top = first
            return frame.maxY - first < height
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

    /// The placeholder rows and fold pills laid out in the viewport, as
    /// buttons VoiceOver can press (the same element for a range while it
    /// stays).
    func accessibilityPills() -> [LeoPillAccessibilityElement] {
        guard exposesPills else { return [] }
        let shown = hiddenRangesInViewport()
        pillElements = shown.map { hidden in
            pillElements.first { $0.hidden == hidden } ?? LeoPillAccessibilityElement(hidden: hidden, stack: self)
        }
        return pillElements
    }

    /// The hidden ranges whose row (a placeholder, or a fold's header) is in
    /// the viewport.
    private func hiddenRangesInViewport() -> [LeoTextProjection.HiddenRange] {
        guard let buffer, !projection.hiddenRanges.isEmpty, let viewport = viewportCharacterRange else { return [] }
        let index = buffer.lineIndex
        let rows = index.line(at: viewport.location)...index.line(at: NSMaxRange(viewport))
        let candidates = projection.hiddenRanges(intersecting: rows.lowerBound...(rows.upperBound + 1))
        return candidates.filter { rows.contains($0.rowLine) }
    }

    /// The button standing for `hidden`, in screen coordinates: a placeholder
    /// row across the view, or a fold's pill; nil when it isn't laid out.
    func screenFrame(ofPlaceholderFor hidden: LeoTextProjection.HiddenRange) -> NSRect? {
        guard let textView, let window = textView.window, let fragment = rowFragment(of: hidden) else { return nil }
        let frame = fragment.layoutFragmentFrame
        let origin = textView.textContainerOrigin
        let rect = if let pill = fragment as? LeoFoldPillFragment {
            pill.pillRect.offsetBy(dx: frame.minX + origin.x, dy: frame.minY + origin.y)
        } else {
            NSRect(x: 0, y: frame.minY + origin.y, width: textView.bounds.width, height: frame.height)
        }
        return window.convertToScreen(textView.convert(rect, to: nil))
    }

    /// The laid-out fragment of the row standing for `hidden`.
    private func rowFragment(of hidden: LeoTextProjection.HiddenRange) -> NSTextLayoutFragment? {
        guard let buffer, let start = buffer.lineIndex.range(ofLine: hidden.rowLine)?.lowerBound,
              let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: start) else { return nil }
        return layoutManager.textLayoutFragment(for: location)
    }

    /// How the fold behind an inline range reads (its pill, its line count).
    func inlinePresentation(of hidden: LeoTextProjection.HiddenRange) -> LeoFoldPresentation {
        foldController?.presentation(of: hidden) ?? .plain(hidden)
    }

    /// The fold whose pill is under `point` (the text view's coordinates).
    func foldPill(at point: NSPoint) -> LeoTextProjection.HiddenRange? {
        guard let textView, !projection.hiddenRanges.isEmpty else { return nil }
        let origin = textView.textContainerOrigin
        let inContainer = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layoutManager.textLayoutFragment(for: inContainer) as? LeoFoldPillFragment,
              projection.hiddenRanges.contains(fragment.hidden) else { return nil }
        let frame = fragment.layoutFragmentFrame
        return fragment.pillRect.offsetBy(dx: frame.minX, dy: frame.minY).contains(inContainer) ? fragment.hidden : nil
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
