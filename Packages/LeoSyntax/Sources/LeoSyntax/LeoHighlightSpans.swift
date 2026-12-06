import Foundation

/// A coloured run of text.
public struct LeoColourSpan: Equatable, Sendable {
    public let range: NSRange
    public let token: LeoSyntaxToken

    public init(range: NSRange, token: LeoSyntaxToken) {
        self.range = range
        self.token = token
    }
}

/// The colours a document is drawn in: sorted, non-overlapping spans, kept
/// in step with edits. The editor's paragraph decorator reads it to colour
/// each paragraph it vends; highlighters write it through a sink.
public struct LeoHighlightSpans: Equatable, Sendable {
    public private(set) var all: [LeoColourSpan] = []

    public init() {}

    /// The spans overlapping `range`, whole (not clipped to it).
    public func spans(in range: NSRange) -> [LeoColourSpan] {
        guard range.length > 0 else { return [] }
        var index = firstIndex(endingAfter: range.location)
        var result: [LeoColourSpan] = []
        while index < all.count, all[index].range.location < NSMaxRange(range) {
            result.append(all[index])
            index += 1
        }
        return result
    }

    /// Replaces the colours inside `range` with `newSpans` (clipped to it);
    /// the parts of spans that stick out of it stay. Returns the extent
    /// whose colours changed, nil when nothing did.
    @discardableResult
    public mutating func replace(in range: NSRange, with newSpans: [LeoColourSpan]) -> NSRange? {
        let upper = NSMaxRange(range)
        let before = firstIndex(endingAfter: range.location)
        var after = before
        while after < all.count, all[after].range.location < upper { after += 1 }
        let overlapping = Array(all[before..<after])

        var outsideBefore: [LeoColourSpan] = []
        var outsideAfter: [LeoColourSpan] = []
        var oldInside: [LeoColourSpan] = []
        for span in overlapping {
            let r = span.range
            if r.location < range.location {
                outsideBefore.append(LeoColourSpan(range: NSRange(location: r.location, length: range.location - r.location), token: span.token))
            }
            if NSMaxRange(r) > upper {
                outsideAfter.append(LeoColourSpan(range: NSRange(location: upper, length: NSMaxRange(r) - upper), token: span.token))
            }
            let inside = NSIntersectionRange(r, range)
            if inside.length > 0 { oldInside.append(LeoColourSpan(range: inside, token: span.token)) }
        }
        let newInside = newSpans.compactMap { span -> LeoColourSpan? in
            let inside = NSIntersectionRange(span.range, range)
            return inside.length > 0 ? LeoColourSpan(range: inside, token: span.token) : nil
        }
        all.replaceSubrange(before..<after, with: outsideBefore + newInside + outsideAfter)
        return Self.changedExtent(from: oldInside, to: newInside)
    }

    /// Brings the spans up to date with an edit just made. `range` is the
    /// edited range in the text after the edit, `delta` the change in length.
    /// Colour inside what the edit replaced is dropped (the next pass redraws
    /// it) except that typing inside a token extends the token.
    public mutating func applyEdit(range: NSRange, delta: Int) {
        let replacedLength = range.length - delta
        guard replacedLength >= 0 else { return }
        let oldEnd = range.location + replacedLength
        var result: [LeoColourSpan] = []
        result.reserveCapacity(all.count + 1)
        for span in all {
            let start = span.range.location
            let end = NSMaxRange(span.range)
            if end <= range.location {
                result.append(span)
            } else if start >= oldEnd {
                result.append(LeoColourSpan(range: NSRange(location: start + delta, length: span.range.length), token: span.token))
            } else if replacedLength == 0, start < range.location, range.location < end {
                result.append(LeoColourSpan(range: NSRange(location: start, length: span.range.length + delta), token: span.token))
            } else {
                if start < range.location {
                    result.append(LeoColourSpan(range: NSRange(location: start, length: range.location - start), token: span.token))
                }
                if end > oldEnd {
                    result.append(LeoColourSpan(range: NSRange(location: range.location + range.length, length: end - oldEnd), token: span.token))
                }
            }
        }
        all = result
    }

    /// Drops the spans that don't touch `window`: colour is kept for what was
    /// painted last, so the model (and every edit's walk over it) stays
    /// bounded however far a big file has been scrolled through.
    public mutating func prune(keeping window: NSRange) {
        let lower = firstIndex(endingAfter: window.location)
        var upper = lower
        while upper < all.count, all[upper].range.location < NSMaxRange(window) { upper += 1 }
        guard lower > 0 || upper < all.count else { return }
        all = Array(all[lower..<upper])
    }

    /// Drops the spans that touch none of `windows` (sorted, disjoint): one
    /// painted window per view of the document.
    public mutating func prune(keeping windows: [NSRange]) {
        guard windows.count != 1 else { return prune(keeping: windows[0]) }
        all = all.filter { span in windows.contains { NSIntersectionRange(span.range, $0).length > 0 } }
    }

    public mutating func removeAll() { all.removeAll() }

    /// The first span ending after `offset` (the lower bound of a search).
    private func firstIndex(endingAfter offset: Int) -> Int {
        var low = 0
        var high = all.count
        while low < high {
            let mid = (low + high) / 2
            if NSMaxRange(all[mid].range) <= offset { low = mid + 1 } else { high = mid }
        }
        return low
    }

    private static func changedExtent(from old: [LeoColourSpan], to new: [LeoColourSpan]) -> NSRange? {
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        let oldDiff = old[prefix..<(old.count - suffix)]
        let newDiff = new[prefix..<(new.count - suffix)]
        let all = oldDiff + newDiff
        guard let first = all.map(\.range.location).min(), let last = all.map({ NSMaxRange($0.range) }).max() else { return nil }
        return NSRange(location: first, length: last - first)
    }
}
