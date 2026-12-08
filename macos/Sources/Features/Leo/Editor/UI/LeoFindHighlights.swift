import AppKit

/// The find bar's matches, as the text view draws them: an overlay painted
/// behind the text from the layout manager's text segments, for the viewport
/// only. (Attributes were the other option, but changing them does not make
/// `NSTextView` repaint fragments it has already laid out.)
struct LeoFindHighlights: Equatable {
    static let matchColor = NSColor.systemYellow.withAlphaComponent(0.32)
    static let currentMatchColor = NSColor.systemYellow.withAlphaComponent(0.85)
    /// Matches painted at most per draw; a viewport never holds more.
    static let maxPainted = 2_000

    /// Match ranges in document order.
    var ranges: [NSRange] = []
    /// The index in `ranges` of the match the selection is on.
    var current: Int?

    /// The index range of the matches overlapping `viewport` (ranges sorted).
    func indices(overlapping viewport: NSRange) -> Range<Int> {
        Self.indices(of: ranges, overlapping: viewport)
    }

    /// The index range of sorted `ranges` overlapping `viewport`, at most `maxPainted` of them
    /// (the replace preview's strikes are found the same way).
    static func indices(of ranges: [NSRange], overlapping viewport: NSRange) -> Range<Int> {
        var low = 0
        var high = ranges.count
        while low < high {
            let mid = (low + high) / 2
            if NSMaxRange(ranges[mid]) <= viewport.location { low = mid + 1 } else { high = mid }
        }
        var end = low
        while end < ranges.count, ranges[end].location < NSMaxRange(viewport), end - low < Self.maxPainted { end += 1 }
        return low..<end
    }
}

extension LeoEditorTextView {
    /// Paints the matches in view behind the text; `rect` limits the work.
    func drawFindHighlights(in rect: NSRect) {
        for box in findHighlightBoxes(in: rect) {
            (box.isCurrent ? LeoFindHighlights.currentMatchColor : LeoFindHighlights.matchColor).setFill()
            box.rect.fill()
        }
    }

    /// The boxes `drawFindHighlights` fills inside `rect`, in view
    /// coordinates, and whether each belongs to the current match.
    func findHighlightBoxes(in rect: NSRect) -> [(rect: NSRect, isCurrent: Bool)] {
        guard !findHighlights.ranges.isEmpty, let layoutManager = textLayoutManager,
              let content = layoutManager.textContentManager,
              !layoutManager.documentRange.isEmpty else { return [] }
        // Before the first layout there is no viewport: the first matches stand in.
        let viewport = viewportCharacterRange ?? NSRange(location: 0, length: textLength)
        let origin = textContainerOrigin
        let document = layoutManager.documentRange.location
        var boxes: [(rect: NSRect, isCurrent: Bool)] = []
        for index in findHighlights.indices(overlapping: viewport) {
            // A match in hidden text draws nothing: its segments would land
            // on the placeholder row standing for it.
            for range in viewStack?.visibleParts(of: findHighlights.ranges[index]) ?? [findHighlights.ranges[index]] {
                guard let start = content.location(document, offsetBy: range.location),
                      let end = content.location(start, offsetBy: range.length),
                      let textRange = NSTextRange(location: start, end: end) else { continue }
                layoutManager.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
                    let box = frame.offsetBy(dx: origin.x, dy: origin.y)
                    if box.intersects(rect) { boxes.append((box, index == findHighlights.current)) }
                    return true
                }
            }
        }
        return boxes
    }
}
