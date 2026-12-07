import AppKit
import LeoKit

/// What the three panes show for the session as it is now: aligned chunks,
/// tinted lines, one document size, the arrows and the Result's notes.
extension LeoMergeViewController {
    /// Applies the session's alignment and tints to the three panes and sizes them.
    func showLayout() {
        guard let session, let agent = agentPane, let yours = yoursPane, let result = resultPane else { return }
        let projections = LeoMergeLayout.projections(for: session.extents, lineHeight: agent.lineHeight)
        let styles = Self.styles(session)
        agent.show(projections.agent, styles: styles.agent, tokens: [:])
        yours.show(projections.yours, styles: styles.yours, tokens: [:])
        result.show(projections.result, styles: styles.result, tokens: [:])
        sizePanes(session)
        placeOverlays()
        scrollSync?.scheduleLevel()
    }

    /// The agent's changed lines (purple) and yours (blue), in their panes
    /// and where each lands in the Result.
    static func styles(_ session: LeoMergeSession) -> (agent: LeoLineStyles, yours: LeoLineStyles, result: LeoLineStyles) {
        var agent: [(lines: Range<Int>, style: LeoLineStyle)] = []
        var yours: [(lines: Range<Int>, style: LeoLineStyle)] = []
        var result: [(lines: Range<Int>, style: LeoLineStyle)] = []
        for (chunk, extent) in zip(session.chunks, session.extents) {
            switch chunk.kind {
            case .unchanged:
                continue
            case .mine:
                yours.append((extent.mine, .added))
                result.append((extent.result, .added))
            case .theirs:
                agent.append((extent.theirs, .removed))
                result.append((extent.result, .removed))
            case .both:
                agent.append((extent.theirs, .removed))
                yours.append((extent.mine, .added))
            case .conflict(let id):
                agent.append((extent.theirs, .removed))
                yours.append((extent.mine, .added))
                result.append((extent.result, session.resolutions[id] == .theirs ? .removed : .added))
            }
        }
        return (LeoLineStyles(agent), LeoLineStyles(yours), LeoLineStyles(result))
    }

    /// One document size for all three: as tall as their aligned rows (with
    /// room for a trailing empty line) and as wide as the longest line, at
    /// least filling the viewport, so they scroll the same distance.
    private func sizePanes(_ session: LeoMergeSession) {
        let panes = [agentPane, yoursPane, resultPane].compactMap { $0 }
        guard let first = panes.first else { return }
        let rows = session.extents.reduce(0) { $0 + max($1.theirs.count, $1.mine.count, $1.result.count) }
        let inset = first.textView.baseTextContainerInset.height
        let height = CGFloat(rows + 2) * first.lineHeight + 2 * inset
        let viewport = panes.reduce(NSSize.zero) { size, pane in
            NSSize(width: max(size.width, pane.scrollView.contentSize.width), height: max(size.height, pane.scrollView.contentSize.height))
        }
        let width = panes.map { $0.contentWidth(forLongestLine: Self.longestLine($0.buffer.lineIndex)) }.max() ?? 0
        let document = NSSize(width: max(width, viewport.width), height: max(height, viewport.height))
        for pane in panes { pane.size(document: document) }
    }

    private static func longestLine(_ index: LeoLineIndex) -> Int {
        (0..<index.lineCount).reduce(0) { longest, line in max(longest, index.range(ofLine: line)?.count ?? 0) }
    }

    // MARK: - Overlays

    /// Puts the arrows beside their chunks and the Result's notes after
    /// their chunks' first lines, for what is on screen.
    func placeOverlays() {
        guard let session, let agent = agentPane, let yours = yoursPane, let result = resultPane else { return }
        var tops: [Int: CGFloat] = [:]
        for (index, extent) in session.extents.enumerated() {
            if let top = top(of: extent.theirs, in: agent) ?? top(of: extent.mine, in: yours) { tops[index] = top }
        }
        gutter.place(tops: tops, rowHeight: agent.lineHeight)
        placeChunkLabels(session, in: result)
    }

    /// The y, in the gutter, of the first of `lines` in `pane`, if it is laid out.
    private func top(of lines: Range<Int>, in pane: LeoDiffSide) -> CGFloat? {
        guard !lines.isEmpty, pane.viewportLines?.contains(lines.lowerBound) == true,
              let top = pane.textTop(ofLine: lines.lowerBound) else { return nil }
        return pane.textView.convert(NSPoint(x: 0, y: top), to: gutter).y
    }

    /// Each changed chunk's note ("yours · merged automatically", "conflict
    /// 1 · agent's side chosen") after its first line in the Result, or in
    /// the room it leaves there when it has no line.
    private func placeChunkLabels(_ session: LeoMergeSession, in result: LeoDiffSide) {
        let textView = result.textView
        for chunk in chunkLabels.keys where chunk >= session.chunks.count {
            chunkLabels.removeValue(forKey: chunk)?.removeFromSuperview()
        }
        var gaps: [String: NSRect]?
        for (index, extent) in session.extents.enumerated() {
            guard let text = session.label(forChunk: index) else {
                chunkLabels[index]?.hide()
                continue
            }
            let overlay = chunkLabels[index] ?? makeChunkLabel(in: textView)
            chunkLabels[index] = overlay
            if !extent.result.isEmpty {
                overlay.show(text, afterLine: extent.result.lowerBound, in: textView)
                continue
            }
            if gaps == nil { gaps = result.gapFrames(in: textView) }
            if let gap = gaps?[LeoMergeLayout.padID(chunk: index, pane: "result")] {
                let row = NSRect(x: gap.minX + textView.textContainerOrigin.x, y: gap.minY, width: gap.width, height: result.lineHeight)
                overlay.show(text, inRow: row)
            } else {
                overlay.hide()
            }
        }
    }

    private func makeChunkLabel(in textView: LeoEditorTextView) -> LeoAgentAnnotationOverlay {
        let overlay = LeoAgentAnnotationOverlay()
        overlay.install(in: textView)
        overlay.textColor = .secondaryLabelColor
        return overlay
    }

    // MARK: - Conflict navigation

    /// Scrolls the focused conflict into view, a third of the way down the
    /// Result, with the caret at its first line.
    func revealFocusedConflict() {
        guard let session, let chunk = session.focusedConflictChunk, session.extents.indices.contains(chunk),
              let result = resultPane else { return }
        let extent = session.extents[chunk]
        let index = result.buffer.lineIndex
        let line = min(extent.result.isEmpty ? extent.result.upperBound : extent.result.lowerBound, max(index.lineCount - 1, 0))
        guard let top = result.textTop(ofLine: line) else { return }
        let clip = result.scrollView.contentView
        result.scroll(to: NSPoint(x: 0, y: max(0, top - clip.bounds.height / 3)))
        scrollSync?.level(from: result)
        if let start = index.range(ofLine: line)?.lowerBound { result.textView.setSelectedRange(NSRange(location: start, length: 0)) }
        placeOverlays()
    }
}
