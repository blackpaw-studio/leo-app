import Foundation

/// An inline diff's text: each hunk's removed lines, then its added ones,
/// among the unchanged lines around them, as one text for a single read-only
/// view. Built from the same rows as the side-by-side layout, so unchanged
/// runs collapse, expand and number alike.
///
/// A collapsed run keeps its lines in the text, hidden behind one placeholder
/// row in `projection`: expanding it reveals them in place. Lines are
/// 0-based, as `LeoTextProjection` numbers them; `Line` numbers are the 1-based
/// ones a gutter shows.
public struct LeoInlineDiffDocument: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case context, removed, added
    }

    public struct Line: Equatable, Sendable {
        public let kind: Kind
        /// The 1-based line in the old version; nil for an added line.
        public let oldNumber: Int?
        /// The 1-based line in the new version; nil for a removed line.
        public let newNumber: Int?
    }

    /// A removed line and the added line it became (intra-line changes apply).
    public struct Pair: Equatable, Sendable {
        public let removed: Int
        public let added: Int
    }

    /// An unchanged run: its lines in this text, and in each version.
    public struct Region: Equatable, Sendable {
        /// The old side's first line, as in the side-by-side layout.
        public let id: Int
        public let old: Range<Int>
        public let new: Range<Int>
        public let lines: Range<Int>
        public let isCollapsed: Bool

        public var placeholder: String { "Show \(old.count) unchanged lines" }
    }

    public let text: String
    public let lines: [Line]
    /// Collapsed runs and a header gap above each hunk.
    public let projection: LeoTextProjection
    public let styles: LeoLineStyles
    public let regions: [Region]
    /// Each hunk's first line, which its header gap sits above.
    public let hunkLines: [Int]
    public let pairs: [Pair]

    public init(hunks: [LeoHunk], oldText: String, newText: String, options: LeoSideBySideLayout.Options) {
        let oldLines = Self.lines(of: oldText)
        let newLines = Self.lines(of: newText)
        var rows = LeoSideBySideRows(options: options, oldLineCount: oldLines.count, newLineCount: newLines.count)
        rows.place(hunks)
        var builder = Builder(
            old: oldLines, new: newLines,
            comments: Dictionary(options.comments.map { (LeoSideBySideLayout.commentGapID($0.id), $0) }, uniquingKeysWith: { first, _ in first }))
        for row in rows.rows { builder.add(row) }
        builder.finish()
        text = builder.texts.map { $0 + "\n" }.joined()
        lines = builder.lines
        projection = LeoTextProjection(builder.elements)
        styles = LeoLineStyles(builder.styleRuns)
        regions = rows.regions.compactMap { builder.region(for: $0) }
        hunkLines = builder.hunkLines
        pairs = builder.pairs
    }

    /// The lines git counts in `text` (a trailing newline opens none).
    private static func lines(of text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        if text.isEmpty || text.hasSuffix("\n") { lines.removeLast() }
        return lines
    }

    private struct Builder {
        let old: [String]
        let new: [String]
        var texts: [String] = []
        var lines: [Line] = []
        var elements: [LeoTextProjection.Element] = []
        var styleRuns: [(lines: Range<Int>, style: LeoLineStyle)] = []
        var hunkLines: [Int] = []
        var pairs: [Pair] = []
        private var removed: [Int] = []
        private var added: [Int] = []
        private static let headerGapPrefix = LeoSideBySideLayout.headerGapID(0).dropLast()
        /// Comment boxes below a change block, waiting for its lines to be placed.
        private var deferredGaps: [(id: String, height: CGFloat)] = []
        /// Header gaps waiting for the next line.
        private var pendingGaps: [(id: String, height: CGFloat)] = []

        /// The comments by their gap id: which line a box below a change block belongs to.
        let comments: [String: LeoSideBySideLayout.Comment]

        init(old: [String], new: [String], comments: [String: LeoSideBySideLayout.Comment]) {
            self.old = old
            self.new = new
            self.comments = comments
        }

        mutating func add(_ row: LeoSideBySideRows.Row) {
            switch row {
            case .pair(let oldLine, let newLine, .change):
                if let oldLine { removed.append(oldLine) }
                if let newLine { added.append(newLine) }
            case .pair(let oldLine, let newLine, .context):
                flushChange()
                appendContext(old: oldLine, new: newLine)
            case .collapsed(let region):
                flushChange()
                let start = texts.count
                for offset in 0..<region.new.count { appendContext(old: region.old.lowerBound + offset, new: region.new.lowerBound + offset) }
                let shown = start..<texts.count
                elements.append(.hidden(lines: shown, placeholder: region.placeholder))
            case .gap(let id, let height) where id.hasPrefix(Self.headerGapPrefix):
                flushChange()
                pendingGaps.append((id, height))
            case .gap(let id, let height):
                // A comment box opens after its line. Inside a change block the line is
                // known once the block is placed; never a header, never a break.
                if removed.isEmpty && added.isEmpty {
                    elements.append(.gap(beforeLine: texts.count, height: height, id: id))
                } else {
                    deferredGaps.append((id, height))
                }
            }
        }

        /// The run in this text: found by its first and last new-version lines.
        func region(for region: LeoSideBySideLayout.Region) -> Region? {
            guard let first = lines.firstIndex(where: { $0.newNumber == region.new.lowerBound + 1 }),
                  let last = lines.lastIndex(where: { $0.newNumber == region.new.upperBound }), first <= last else { return nil }
            return Region(id: region.id, old: region.old, new: region.new, lines: first..<(last + 1), isCollapsed: region.isCollapsed)
        }

        mutating func finish() {
            flushChange()
            flushGaps()
        }

        private mutating func flushGaps() {
            for gap in pendingGaps { elements.append(.gap(beforeLine: texts.count, height: gap.height, id: gap.id)) }
            pendingGaps = []
        }

        private mutating func flushChange() {
            guard !removed.isEmpty || !added.isEmpty else { return }
            let first = texts.count
            for line in removed { append(old[line], Line(kind: .removed, oldNumber: line + 1, newNumber: nil), style: .removed) }
            for line in added { append(new[line], Line(kind: .added, oldNumber: nil, newNumber: line + 1), style: .added) }
            for offset in 0..<min(removed.count, added.count) { pairs.append(Pair(removed: first + offset, added: first + removed.count + offset)) }
            removed = []
            added = []
            for gap in deferredGaps {
                let below = comments[gap.id].flatMap { comment in
                    (first..<texts.count).first { line in
                        let number = comment.side == .old ? lines[line].oldNumber : lines[line].newNumber
                        return number == comment.line + 1
                    }
                }
                elements.append(.gap(beforeLine: below.map { $0 + 1 } ?? texts.count, height: gap.height, id: gap.id))
            }
            deferredGaps = []
        }

        private mutating func appendContext(old oldLine: Int?, new newLine: Int?) {
            let text = newLine.map { new[$0] } ?? oldLine.map { old[$0] } ?? ""
            append(text, Line(kind: .context, oldNumber: oldLine.map { $0 + 1 }, newNumber: newLine.map { $0 + 1 }), style: nil)
        }

        private mutating func append(_ text: String, _ line: Line, style: LeoLineStyle?) {
            if !pendingGaps.isEmpty {
                hunkLines.append(texts.count)
                flushGaps()
            }
            if let style {
                if let last = styleRuns.last, last.style == style, last.lines.upperBound == texts.count {
                    styleRuns[styleRuns.count - 1].lines = last.lines.lowerBound..<(texts.count + 1)
                } else {
                    styleRuns.append((texts.count..<(texts.count + 1), style))
                }
            }
            texts.append(text)
            lines.append(line)
        }
    }
}
