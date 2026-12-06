import CoreGraphics
import Foundation

/// How a side-by-side diff lays out one file: a projection per side, so every
/// pair of lines shown beside each other sits at the same height. Each side is
/// the whole file (old: the base text, new: the tip), with the unchanged runs
/// between hunks hidden behind one "Show N unchanged lines" row each, a header
/// gap above every hunk on both sides, a pad on the shorter side of every
/// change, and each comment box's height mirrored on the side without it.
///
/// Alignment is computed, not measured: the views pin their line height, so a
/// row is `lineHeight` tall on both sides and equal rows give equal heights.
/// Lines are 0-based, as `LeoTextProjection` numbers them; line counts are
/// git's (a trailing newline opens no line: see `gitLineCount(of:)`).
public struct LeoSideBySideLayout: Equatable, Sendable {
    public enum Side: Hashable, Sendable {
        case old, new
    }

    /// A box below one line of one side (a comment): its height opens on both sides.
    public struct Comment: Equatable, Sendable {
        public let id: String
        public let side: Side
        public let line: Int
        public let height: CGFloat

        public init(id: String, side: Side, line: Int, height: CGFloat) {
            self.id = id
            self.side = side
            self.line = line
            self.height = height
        }
    }

    public struct Options: Equatable, Sendable {
        public var lineHeight: CGFloat
        public var headerHeight: CGFloat
        /// Collapse Unchanged Lines (on by default).
        public var collapsesUnchanged: Bool
        /// The ids of the unchanged regions the user expanded.
        public var expanded: Set<Int>
        public var comments: [Comment]

        public init(
            lineHeight: CGFloat, headerHeight: CGFloat, collapsesUnchanged: Bool = true, expanded: Set<Int> = [], comments: [Comment] = []
        ) {
            self.lineHeight = lineHeight
            self.headerHeight = headerHeight
            self.collapsesUnchanged = collapsesUnchanged
            self.expanded = expanded
            self.comments = comments
        }
    }

    /// A run of unchanged lines before, between or after the hunks.
    public struct Region: Equatable, Sendable {
        /// Its first old line: the old side is a fixed revision, so the id
        /// holds while the tip is edited and the diff refreshes.
        public let id: Int
        public let old: Range<Int>
        public let new: Range<Int>
        public let isCollapsed: Bool

        public var placeholder: String { "Show \(old.count) unchanged lines" }
    }

    /// Two lines shown beside each other on one row.
    public struct Pair: Equatable, Sendable {
        public let old: Int
        public let new: Int
        /// A removed line beside an added one (intra-line changes apply).
        public let isChange: Bool
    }

    /// Where a hunk starts on each side: the line its header gap is above
    /// (for a side the hunk has no lines on, the line after the hunk).
    public struct HunkAnchor: Equatable, Sendable {
        public let old: Int
        public let new: Int
    }

    /// Shorter runs stay shown: the placeholder row would cost as much.
    public static let minimumCollapsedLines = 2

    public static func headerGapID(_ hunk: Int) -> String { "hunk-\(hunk)" }
    public static func commentGapID(_ id: String) -> String { "comment-\(id)" }

    /// The lines git counts in `text`: a trailing newline opens no line, and
    /// an empty text has none.
    public static func gitLineCount(of text: String) -> Int {
        let index = LeoLineIndex(text)
        return text.isEmpty || text.hasSuffix("\n") ? index.lineCount - 1 : index.lineCount
    }

    public let old: LeoTextProjection
    public let new: LeoTextProjection
    public let oldStyles: LeoLineStyles
    public let newStyles: LeoLineStyles
    public let regions: [Region]
    public let pairs: [Pair]
    public let hunkAnchors: [HunkAnchor]
    /// Empty height after each side's last line, so both sides end level:
    /// the gaps before the line past each side's end.
    public let oldTrailingPad: CGFloat
    public let newTrailingPad: CGFloat
    /// Rows each side shows: its lines (a placeholder counts once).
    private let oldRows: Int
    private let newRows: Int
    private let lineHeight: CGFloat

    public init(hunks: [LeoHunk], oldLineCount: Int, newLineCount: Int, options: Options) {
        var rows = LeoSideBySideRows(options: options, oldLineCount: max(oldLineCount, 0), newLineCount: max(newLineCount, 0))
        rows.place(hunks)
        let sides = LeoSideBySideSides(rows: rows, options: options)
        old = LeoTextProjection(sides.old.elements)
        new = LeoTextProjection(sides.new.elements)
        oldStyles = LeoLineStyles(sides.old.styleRuns)
        newStyles = LeoLineStyles(sides.new.styleRuns)
        oldTrailingPad = sides.old.trailingPad
        newTrailingPad = sides.new.trailingPad
        oldRows = sides.old.rows
        newRows = sides.new.rows
        regions = rows.regions
        hunkAnchors = rows.anchors
        pairs = rows.rows.compactMap { row in
            guard case .pair(let old?, let new?, let kind) = row else { return nil }
            return Pair(old: old, new: new, isChange: kind == .change)
        }
        lineHeight = options.lineHeight
    }

    public func projection(_ side: Side) -> LeoTextProjection { side == .old ? old : new }
    public func styles(_ side: Side) -> LeoLineStyles { side == .old ? oldStyles : newStyles }
    public func trailingPad(_ side: Side) -> CGFloat { side == .old ? oldTrailingPad : newTrailingPad }

    /// The side's whole display height: its rows and gaps, the trailing pad
    /// among them (the same on both sides).
    public func height(_ side: Side) -> CGFloat {
        let rows = side == .old ? oldRows : newRows
        return CGFloat(rows) * lineHeight + projection(side).gaps.reduce(0) { $0 + $1.height }
    }
}

/// The rows of a side-by-side diff, top to bottom, before they become
/// projections: lines beside each other (either side may be missing),
/// placeholder rows, and gaps that open on both sides.
struct LeoSideBySideRows {
    enum Kind: Equatable { case context, change }

    enum Row: Equatable {
        case pair(old: Int?, new: Int?, kind: Kind)
        case collapsed(LeoSideBySideLayout.Region)
        case gap(id: String, height: CGFloat)
    }

    let options: LeoSideBySideLayout.Options
    let oldLineCount: Int
    let newLineCount: Int
    private(set) var rows: [Row] = []
    private(set) var regions: [LeoSideBySideLayout.Region] = []
    private(set) var anchors: [LeoSideBySideLayout.HunkAnchor] = []
    /// The next line not placed yet, per side.
    private var oldNext = 0
    private var newNext = 0
    /// The row each placed line is on, for the comments below it.
    private var oldRowOfLine: [Int: Int] = [:]
    private var newRowOfLine: [Int: Int] = [:]

    init(options: LeoSideBySideLayout.Options, oldLineCount: Int, newLineCount: Int) {
        self.options = options
        self.oldLineCount = oldLineCount
        self.newLineCount = newLineCount
    }

    mutating func place(_ hunks: [LeoHunk]) {
        for (index, hunk) in hunks.enumerated() {
            let oldFirst = min(max(hunk.oldCount == 0 ? hunk.oldStart : hunk.oldStart - 1, oldNext), oldLineCount)
            let newFirst = min(max(hunk.newCount == 0 ? hunk.newStart : hunk.newStart - 1, newNext), newLineCount)
            placeRegion(old: oldNext..<oldFirst, new: newNext..<newFirst)
            anchors.append(.init(old: oldFirst, new: newFirst))
            rows.append(.gap(id: LeoSideBySideLayout.headerGapID(index), height: options.headerHeight))
            placeLines(of: hunk)
        }
        placeRegion(old: oldNext..<max(oldLineCount, oldNext), new: newNext..<max(newLineCount, newNext))
        placeComments()
    }

    // MARK: Unchanged runs

    private mutating func placeRegion(old: Range<Int>, new: Range<Int>) {
        guard !old.isEmpty || !new.isEmpty else { return }
        let id = old.lowerBound
        let collapses = options.collapsesUnchanged && !options.expanded.contains(id) && old.count == new.count
            && old.count >= LeoSideBySideLayout.minimumCollapsedLines
        let region = LeoSideBySideLayout.Region(id: id, old: old, new: new, isCollapsed: collapses)
        regions.append(region)
        guard !collapses else {
            rows.append(.collapsed(region))
            oldNext = old.upperBound
            newNext = new.upperBound
            return
        }
        // Beside each other; a run that is longer on one side (a diff that no
        // longer matches its text) shows the rest alone.
        for offset in 0..<max(old.count, new.count) {
            placePair(old: offset < old.count ? old.lowerBound + offset : nil, new: offset < new.count ? new.lowerBound + offset : nil, kind: .context)
        }
    }

    // MARK: Hunks

    private mutating func placeLines(of hunk: LeoHunk) {
        var removed: [Int] = []
        var added: [Int] = []
        func flushChange() {
            for offset in 0..<max(removed.count, added.count) {
                placePair(old: removed[safe: offset], new: added[safe: offset], kind: .change)
            }
            removed = []
            added = []
        }
        for line in hunk.lines {
            switch line.kind {
            case .context:
                flushChange()
                placePair(old: oldLine(line.oldNumber), new: newLine(line.newNumber), kind: .context)
            case .removed:
                if let old = oldLine(line.oldNumber), !removed.contains(old) { removed.append(old) }
            case .added:
                if let new = newLine(line.newNumber), !added.contains(new) { added.append(new) }
            case .noNewlineMarker:
                break
            }
        }
        flushChange()
    }

    /// A hunk line's 0-based old line, if it is in the text and not placed yet.
    private func oldLine(_ number: Int?) -> Int? {
        number.map { $0 - 1 }.flatMap { (oldNext..<oldLineCount).contains($0) ? $0 : nil }
    }

    private func newLine(_ number: Int?) -> Int? {
        number.map { $0 - 1 }.flatMap { (newNext..<newLineCount).contains($0) ? $0 : nil }
    }

    /// One row; any lines a hunk skipped over (a diff that doesn't match its
    /// text) are placed first, alone, so every line has a row.
    private mutating func placePair(old: Int?, new: Int?, kind: Kind) {
        if let old, old > oldNext {
            for skipped in oldNext..<old { appendRow(old: skipped, new: nil, kind: .context) }
        }
        if let new, new > newNext {
            for skipped in newNext..<new { appendRow(old: nil, new: skipped, kind: .context) }
        }
        appendRow(old: old.flatMap { $0 >= oldNext ? $0 : nil }, new: new.flatMap { $0 >= newNext ? $0 : nil }, kind: kind)
    }

    private mutating func appendRow(old: Int?, new: Int?, kind: Kind) {
        guard old != nil || new != nil else { return }
        if let old {
            oldRowOfLine[old] = rows.count
            oldNext = old + 1
        }
        if let new {
            newRowOfLine[new] = rows.count
            newNext = new + 1
        }
        rows.append(.pair(old: old, new: new, kind: kind))
    }

    // MARK: Comments

    /// Each comment's box opens below its line's row, on both sides; one on a
    /// line with no row (hidden, or not in the text) has nowhere to go.
    private mutating func placeComments() {
        var below: [Int: [LeoSideBySideLayout.Comment]] = [:]
        for comment in options.comments {
            let row = comment.side == .old ? oldRowOfLine[comment.line] : newRowOfLine[comment.line]
            if let row { below[row, default: []].append(comment) }
        }
        guard !below.isEmpty else { return }
        rows = rows.enumerated().flatMap { index, row in
            [row] + (below[index] ?? []).map { Row.gap(id: LeoSideBySideLayout.commentGapID($0.id), height: max($0.height, 0)) }
        }
    }
}

/// Turns rows into each side's projection elements, line styles and
/// trailing pad: a gap waits until its side's next line, and a row a side has
/// no line on is a pad of one row on that side.
struct LeoSideBySideSides {
    struct Side {
        var elements: [LeoTextProjection.Element] = []
        var styleRuns: [(lines: Range<Int>, style: LeoLineStyle)] = []
        var rows = 0
        var trailingPad: CGFloat = 0
        /// Gaps waiting for the side's next line.
        fileprivate var pending: [(id: String, height: CGFloat, isPad: Bool)] = []

        fileprivate mutating func flush(before line: Int) {
            elements += pending.map { .gap(beforeLine: line, height: $0.height, id: $0.id) }
            pending = []
        }

        fileprivate mutating func style(_ line: Int, _ style: LeoLineStyle) {
            if let last = styleRuns.last, last.style == style, last.lines.upperBound == line {
                styleRuns[styleRuns.count - 1].lines = last.lines.lowerBound..<(line + 1)
            } else {
                styleRuns.append((line..<(line + 1), style))
            }
        }

        /// One more row of pad: it joins a pad already waiting, or starts one called `id`.
        fileprivate mutating func pad(_ height: CGFloat, id: String) -> Bool {
            if let last = pending.last, last.isPad {
                pending[pending.count - 1].height += height
                return false
            }
            pending.append((id, height, true))
            return true
        }
    }

    private(set) var old = Side()
    private(set) var new = Side()
    private var padCount = 0

    init(rows: LeoSideBySideRows, options: LeoSideBySideLayout.Options) {
        for row in rows.rows {
            switch row {
            case .pair(let oldLine, let newLine, let kind):
                Self.place(oldLine, in: &old, style: kind == .change ? .removed : nil, lineHeight: options.lineHeight, padCount: &padCount)
                Self.place(newLine, in: &new, style: kind == .change ? .added : nil, lineHeight: options.lineHeight, padCount: &padCount)
            case .collapsed(let region):
                for (side, lines) in [(\Self.old, region.old), (\Self.new, region.new)] {
                    self[keyPath: side].flush(before: lines.lowerBound)
                    self[keyPath: side].elements.append(.hidden(lines: lines, placeholder: region.placeholder))
                    self[keyPath: side].rows += 1
                }
            case .gap(let id, let height):
                old.pending.append((id, height, false))
                new.pending.append((id, height, false))
            }
        }
        // What waits after a side's last line (pads, comment boxes) is room
        // after it: gaps before the line past its end, laid out like any other.
        old.trailingPad = old.pending.reduce(0) { $0 + $1.height }
        new.trailingPad = new.pending.reduce(0) { $0 + $1.height }
        old.flush(before: rows.oldLineCount)
        new.flush(before: rows.newLineCount)
    }

    private static func place(_ line: Int?, in side: inout Side, style: LeoLineStyle?, lineHeight: CGFloat, padCount: inout Int) {
        guard let line else {
            if side.pad(lineHeight, id: "pad-\(padCount)") { padCount += 1 }
            return
        }
        side.flush(before: line)
        side.rows += 1
        if let style { side.style(line, style) }
    }
}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
