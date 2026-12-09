import CoreGraphics
import Foundation

/// How one view displays a text's lines, without changing the text (engine
/// spec, § Display projection): a hidden range shows as one placeholder row
/// (folds, collapsed unchanged lines), and a gap is empty height above a
/// line for an overlay view to fill (hunk headers, comment boxes). Lines
/// are 0-based, as `LeoLineIndex` numbers them.
///
/// Hidden ranges are sorted and disjoint: one that overlaps an earlier one
/// is dropped, so the outermost wins. Gaps are sorted by line, keeping the
/// order they were given in; several before one line stack, and their
/// heights sum.
public struct LeoTextProjection: Equatable, Sendable {
    public enum Element: Equatable, Sendable {
        /// `lines` show as one row on their first line, labelled `placeholder`.
        case hidden(lines: Range<Int>, placeholder: String, presentation: HiddenRange.Presentation = .row)
        /// `height` of empty space above `beforeLine`, for the overlay `id`.
        case gap(beforeLine: Int, height: CGFloat, id: String)
    }

    public struct HiddenRange: Equatable, Sendable {
        /// How the range shows.
        public enum Presentation: Equatable, Sendable {
            /// One placeholder row on the range's first line.
            case row
            /// No row at all: the lines vanish into the line above (the
            /// host), whose own fragment draws any marker. An inline range
            /// needs a host line above it.
            case inline
        }

        public let lines: Range<Int>
        public let placeholder: String
        public let presentation: Presentation

        public init(lines: Range<Int>, placeholder: String, presentation: Presentation = .row) {
            self.lines = lines
            self.placeholder = placeholder
            self.presentation = presentation
        }

        /// The rows this range removes from the display.
        fileprivate var rowsRemoved: Int { presentation == .inline ? lines.count : lines.count - 1 }

        /// The line whose row the range's first display row is: the first
        /// line of a row range, the host above an inline one.
        /// The first display row the range takes (a row range's placeholder)
        /// or lets through (the first line after an inline one).
        fileprivate func firstRow(removedBefore: Int) -> Int { lines.lowerBound - removedBefore }

        fileprivate var anchorLine: Int { presentation == .inline ? lines.lowerBound - 1 : lines.lowerBound }

        /// The lines whose display the range changes: an inline range's host
        /// too, whose row draws the range's marker.
        fileprivate var displayedLines: Range<Int> { anchorLine..<lines.upperBound }
    }

    public struct Gap: Equatable, Sendable {
        public let line: Int
        public let height: CGFloat
        public let id: String

        public init(line: Int, height: CGFloat, id: String) {
            self.line = line
            self.height = height
            self.id = id
        }
    }

    /// How a line displays.
    public enum Role: Equatable, Sendable {
        case visible
        /// The first line of a hidden range: its row shows the placeholder.
        case placeholder(HiddenRange)
        /// Any other line of a hidden range: no row at all.
        case hidden(HiddenRange)
    }

    public static let identity = LeoTextProjection()

    public let hiddenRanges: [HiddenRange]
    public let gaps: [Gap]
    /// Rows the hidden ranges before each one removed (`hiddenRanges.count + 1` entries).
    private let rowsRemovedBefore: [Int]

    public init(_ elements: [Element] = []) {
        var hidden: [HiddenRange] = []
        var gaps: [Gap] = []
        for element in elements {
            switch element {
            case .hidden(let lines, let placeholder, let presentation):
                hidden.append(HiddenRange(
                    lines: max(lines.lowerBound, 0)..<max(lines.upperBound, 0), placeholder: placeholder, presentation: presentation
                ))
            case .gap(let line, let height, let id):
                guard line >= 0 else { continue }
                gaps.append(Gap(line: line, height: max(height, 0), id: id))
            }
        }
        self.init(hidden: hidden, gaps: gaps)
    }

    private init(hidden: [HiddenRange], gaps: [Gap]) {
        let sorted = hidden.filter { !$0.lines.isEmpty }.sorted {
            ($0.lines.lowerBound, -$0.lines.count) < ($1.lines.lowerBound, -$1.lines.count)
        }
        hiddenRanges = sorted.reduce(into: []) { kept, range in
            if let last = kept.last, range.lines.lowerBound < last.lines.upperBound { return }
            // An inline range needs a visible host: none above, or one inside the range before, means no fold.
            if range.presentation == .inline, range.anchorLine < max(kept.last?.lines.upperBound ?? 0, 0) || range.anchorLine < 0 { return }
            kept.append(range)
        }
        // Stable: gaps on one line keep their given order.
        self.gaps = gaps.enumerated().sorted { ($0.element.line, $0.offset) < ($1.element.line, $1.offset) }.map(\.element)
        rowsRemovedBefore = hiddenRanges.reduce(into: [0]) { $0.append($0.last! + $1.rowsRemoved) }
    }

    public var isIdentity: Bool { hiddenRanges.isEmpty && gaps.isEmpty }

    /// Hidden ranges first, then gaps, each in order.
    public var elements: [Element] {
        hiddenRanges.map { .hidden(lines: $0.lines, placeholder: $0.placeholder, presentation: $0.presentation) }
            + gaps.map { .gap(beforeLine: $0.line, height: $0.height, id: $0.id) }
    }

    // MARK: - Rows

    public func role(ofLine line: Int) -> Role {
        guard let index = hiddenIndex(atOrBefore: line), hiddenRanges[index].lines.contains(line) else { return .visible }
        let range = hiddenRanges[index]
        return line == range.lines.lowerBound && range.presentation == .row ? .placeholder(range) : .hidden(range)
    }

    /// The inline range hidden right below host line `line`, whose fragment
    /// draws the fold's marker.
    public func inlineFold(endingAfterLine line: Int) -> HiddenRange? {
        guard let index = hiddenIndex(atOrBefore: line + 1) else { return nil }
        let range = hiddenRanges[index]
        return range.presentation == .inline && range.lines.lowerBound == line + 1 ? range : nil
    }

    /// The row `line` displays on; a hidden line's is its placeholder's.
    public func displayRow(forLine line: Int) -> Int {
        guard let index = hiddenIndex(atOrBefore: line) else { return line }
        let range = hiddenRanges[index].lines
        if range.contains(line) { return hiddenRanges[index].anchorLine - rowsRemovedBefore[index] }
        return line - rowsRemovedBefore[index + 1]
    }

    /// The line row `row` shows (a placeholder row shows its range's first
    /// line; an inline range has no row, so the line after it); nil for a negative row. Rows past the text map past it too.
    public func line(forDisplayRow row: Int) -> Int? {
        guard row >= 0 else { return nil }
        var low = 0
        var high = hiddenRanges.count
        // The last hidden range whose placeholder row is at or before `row`.
        while low < high {
            let mid = (low + high) / 2
            if hiddenRanges[mid].firstRow(removedBefore: rowsRemovedBefore[mid]) <= row { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return row }
        let index = low - 1
        let placeholderRow = hiddenRanges[index].firstRow(removedBefore: rowsRemovedBefore[index])
        return row == placeholderRow && hiddenRanges[index].presentation == .row ? hiddenRanges[index].lines.lowerBound : row + rowsRemovedBefore[index + 1]
    }

    /// The last hidden range starting at or before `line`.
    private func hiddenIndex(atOrBefore line: Int) -> Int? {
        var low = 0
        var high = hiddenRanges.count
        while low < high {
            let mid = (low + high) / 2
            if hiddenRanges[mid].lines.lowerBound <= line { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? low - 1 : nil
    }

    /// The hidden ranges with any line in `lines`.
    public func hiddenRanges(intersecting lines: ClosedRange<Int>) -> [HiddenRange] {
        let first = hiddenIndex(atOrBefore: lines.lowerBound) ?? 0
        return hiddenRanges[first...].prefix { $0.lines.lowerBound <= lines.upperBound }.filter { $0.lines.overlaps(lines) }
    }

    // MARK: - Gaps

    /// The total height of the gaps above `line`.
    public func gapHeight(beforeLine line: Int) -> CGFloat {
        gaps(beforeLine: line).reduce(0) { $0 + $1.height }
    }

    /// The gaps above `line`, top to bottom.
    public func gaps(beforeLine line: Int) -> ArraySlice<Gap> {
        gaps(in: line..<(line + 1))
    }

    /// The gaps above the lines of `lines`, in order.
    public func gaps(in lines: Range<Int>) -> ArraySlice<Gap> {
        let start = firstGap(atOrAfter: lines.lowerBound)
        let end = firstGap(atOrAfter: lines.upperBound)
        return gaps[start..<max(start, end)]
    }

    private func firstGap(atOrAfter line: Int) -> Int {
        var low = 0
        var high = gaps.count
        while low < high {
            let mid = (low + high) / 2
            if gaps[mid].line < line { low = mid + 1 } else { high = mid }
        }
        return low
    }

    // MARK: - Changes

    /// The same projection without the hidden ranges touching `lines`.
    public func removingHidden(intersecting lines: ClosedRange<Int>) -> LeoTextProjection {
        LeoTextProjection(hidden: hiddenRanges.filter { !$0.lines.overlaps(lines) }, gaps: gaps)
    }

    /// The same projection without the hidden ranges touching any of `lines`: what removing them one after
    /// another leaves, in one pass.
    public func removingHidden(intersectingAny lines: [ClosedRange<Int>]) -> LeoTextProjection {
        let removed = leoCoalesced(lines.map { $0.lowerBound..<($0.upperBound + 1) })
        guard !removed.isEmpty else { return self }
        return LeoTextProjection(hidden: hiddenRanges.filter { !Self.overlapsAny($0.lines, in: removed) }, gaps: gaps)
    }

    /// Whether `lines` overlaps one of `sorted` (disjoint, ascending).
    private static func overlapsAny(_ lines: Range<Int>, in sorted: [Range<Int>]) -> Bool {
        var low = 0
        var high = sorted.count
        while low < high {
            let mid = (low + high) / 2
            if sorted[mid].upperBound <= lines.lowerBound { low = mid + 1 } else { high = mid }
        }
        return low < sorted.count && sorted[low].lowerBound < lines.upperBound
    }

    /// The hidden ranges `edit` (to the text `lines` indexes) would change:
    /// it replaces some of their text or joins it to a visible line. A view
    /// reveals these before the edit lands, so no edit reaches hidden text.
    public func hiddenRanges(touchedBy edit: LeoLineEdit, in lines: LeoLineIndex) -> [HiddenRange] {
        guard !hiddenRanges.isEmpty else { return [] }
        let shift = LeoLineShift(edit, in: lines)
        return hiddenRanges(intersecting: shift.startLine...shift.endLine).filter { shift.touches($0.lines) }
    }

    /// The projection after `edit`, made to the text `lines` indexes: each
    /// element stays on its text. Lines inserted or deleted above an element
    /// move it; inside a hidden range they grow or shrink it. A gap whose
    /// line was merged into the line above moves there (and sums with any
    /// gap already there). A hidden range keeps only lines that were wholly
    /// inside it, and goes when none are left.
    ///
    /// An edit that keeps every line's number changes none of this, and returns `self`.
    public func applying(_ edit: LeoLineEdit, in lines: LeoLineIndex) -> LeoTextProjection {
        guard !isIdentity else { return self }
        let shift = LeoLineShift(edit, in: lines)
        return shift.keepsLineNumbers ? self : applied(shift, edit, in: lines)
    }

    /// `applying` without its fast path. The tests hold the two equal.
    func appliedInFull(_ edit: LeoLineEdit, in lines: LeoLineIndex) -> LeoTextProjection {
        guard !isIdentity else { return self }
        return applied(LeoLineShift(edit, in: lines), edit, in: lines)
    }

    private func applied(_ shift: LeoLineShift, _ edit: LeoLineEdit, in lines: LeoLineIndex) -> LeoTextProjection {
        LeoTextProjection(
            hidden: hiddenRanges.compactMap { range in
                guard !(range.presentation == .inline && shift.detachesHost(range.lines.lowerBound - 1, by: edit, in: lines)) else { return nil }
                return shift.range(range.lines).map {
                    HiddenRange(lines: $0, placeholder: range.placeholder, presentation: range.presentation)
                }
            },
            gaps: gaps.map { Gap(line: shift.anchor($0.line), height: $0.height, id: $0.id) }
        )
    }

    /// The lines that display differently than under `old`, coalesced: each
    /// hidden range in one but not the other, and each line whose total gap
    /// height differs. A view redisplays only these.
    public func changedLines(from old: LeoTextProjection) -> [Range<Int>] {
        let gapLines = Set(gaps.map(\.line) + old.gaps.map(\.line))
            .filter { gapHeight(beforeLine: $0) != old.gapHeight(beforeLine: $0) }
        return leoCoalesced(Self.differing(hiddenRanges, old.hiddenRanges) + gapLines.map { $0..<($0 + 1) })
    }

    /// The displayed lines of the ranges in one sorted list but not the other
    /// (a merge, not a search: fold-all has thousands of ranges).
    private static func differing(_ new: [HiddenRange], _ old: [HiddenRange]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var (i, j) = (0, 0)
        while i < new.count, j < old.count {
            let (a, b) = (new[i], old[j])
            if a == b {
                i += 1
                j += 1
            } else if a.lines == b.lines {
                result.append(min(a.displayedLines.lowerBound, b.displayedLines.lowerBound)..<a.lines.upperBound)
                i += 1
                j += 1
            } else if (a.lines.lowerBound, a.lines.upperBound) < (b.lines.lowerBound, b.lines.upperBound) {
                result.append(a.displayedLines)
                i += 1
            } else {
                result.append(b.displayedLines)
                j += 1
            }
        }
        return result + new[i...].map(\.displayedLines) + old[j...].map(\.displayedLines)
    }
}
