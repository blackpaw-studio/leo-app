import Foundation

/// One foldable block, in 0-based lines: a header line, a body, and the line
/// that closes it. Folding hides the body, and the closing line too when it
/// holds nothing but delimiters (`}`, `)`, `]`, then an optional `,` or `;`),
/// so `init(…) {` folds to `init(…) { ··· 1 line }` on one row. A closing
/// line with more on it (`} else {`) stays visible.
///
/// An indentation block (Python) has no closing line: its `endLine` is the
/// last body line, and folding hides through it, counting it as body.
public struct LeoFoldRange: Equatable, Sendable {
    public let startLine: Int
    public let endLine: Int
    /// Folding hides `endLine` along with the body.
    public let hidesClosingLine: Bool
    /// `endLine` is a closing delimiter line, not a body line.
    public let closesWithDelimiters: Bool

    /// `closesWithDelimiters` defaults to `hidesClosingLine`: a hidden closing line is a delimiter line.
    public init(startLine: Int, endLine: Int, hidesClosingLine: Bool, closesWithDelimiters: Bool? = nil) {
        self.startLine = startLine
        self.endLine = endLine
        self.hidesClosingLine = hidesClosingLine
        self.closesWithDelimiters = closesWithDelimiters ?? hidesClosingLine
    }

    /// The range of a block from `startLine` to `endLine`, or nil when it
    /// has no body line to hide. `closingLineText` is the text of `endLine`:
    /// delimiters only (`}`) or empty (an indentation block) hide it with
    /// the body; anything else (`} else {`) keeps it visible.
    public static func make(startLine: Int, endLine: Int, closingLineText: String) -> LeoFoldRange? {
        let trimmed = closingLineText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isIndentation = trimmed.isEmpty
        let range = LeoFoldRange(
            startLine: startLine, endLine: endLine,
            hidesClosingLine: isIndentation || isClosingDelimiters(trimmed),
            closesWithDelimiters: !isIndentation && isClosingDelimiters(trimmed)
        )
        return range.isFoldable ? range : nil
    }

    /// The lines folding hides.
    public var hiddenLines: Range<Int> {
        let lower = startLine + 1
        return lower..<max(hidesClosingLine ? endLine + 1 : endLine, lower)
    }

    /// The body lines folding hides: what the placeholder counts. A hidden
    /// delimiter line is not one.
    public var bodyLineCount: Int { hiddenLines.count - (hidesClosingLine && closesWithDelimiters ? 1 : 0) }

    fileprivate var isFoldable: Bool { startLine >= 0 && bodyLineCount >= 1 }

    fileprivate func contains(line: Int) -> Bool { startLine <= line && line <= endLine }

    private static let closers: Set<Character> = ["}", ")", "]"]

    /// Whether already-trimmed `text` is delimiters with an optional `,` or `;`.
    private static func isClosingDelimiters(_ text: String) -> Bool {
        var rest = Substring(text)
        if let last = rest.last, last == "," || last == ";" { rest = rest.dropLast() }
        return !rest.isEmpty && rest.allSatisfy(closers.contains)
    }
}

/// How a fold's placeholder reads, given the body lines it hides.
public struct LeoFoldLabels: Sendable {
    public let placeholder: @Sendable (_ bodyLines: Int) -> String

    public init(placeholder: @escaping @Sendable (_ bodyLines: Int) -> String) {
        self.placeholder = placeholder
    }

    /// `··· 1 line`, `··· 12 lines`.
    public static let standard = LeoFoldLabels { $0 == 1 ? "··· 1 line" : "··· \($0) lines" }
}

/// The folds of one text view: every foldable range, and which are folded
/// (engine spec, § Folding). Folds live here, not in the projection, so
/// nesting survives: opening an outer fold shows the inner ones still folded.
/// The projection gets only the outermost folded ranges.
///
/// Ranges are sorted by header line, with one per header (the outermost) and
/// only foldable ones. A fold is keyed by its header line and exists only
/// while a range starts there.
public struct LeoFoldModel: Equatable, Sendable {
    public let ranges: [LeoFoldRange]
    public let folded: Set<Int>

    public init(ranges: [LeoFoldRange] = [], folded: Set<Int> = []) {
        let normalised = Self.normalised(ranges)
        self.ranges = normalised
        self.folded = folded.intersection(normalised.map(\.startLine))
    }

    public var isEmpty: Bool { ranges.isEmpty }

    public func isFolded(startLine: Int) -> Bool { folded.contains(startLine) }

    // MARK: - Folding

    /// Folds the innermost range holding `line` that is not folded yet, so
    /// folding again on a folded header folds its parent.
    public func folding(at line: Int) -> LeoFoldModel {
        guard let range = innermost(holding: line, where: { !folded.contains($0.startLine) }) else { return self }
        return LeoFoldModel(ranges: ranges, folded: folded.union([range.startLine]))
    }

    /// Opens the innermost folded range holding `line`.
    public func unfolding(at line: Int) -> LeoFoldModel {
        guard let range = innermost(holding: line, where: { folded.contains($0.startLine) }) else { return self }
        return LeoFoldModel(ranges: ranges, folded: folded.subtracting([range.startLine]))
    }

    /// Flips the fold whose header is `startLine`; a line that heads no range changes nothing.
    public func toggling(startLine: Int) -> LeoFoldModel {
        guard ranges.contains(where: { $0.startLine == startLine }) else { return self }
        let next = folded.contains(startLine) ? folded.subtracting([startLine]) : folded.union([startLine])
        return LeoFoldModel(ranges: ranges, folded: next)
    }

    public func foldingAll() -> LeoFoldModel {
        LeoFoldModel(ranges: ranges, folded: Set(ranges.map(\.startLine)))
    }

    public func unfoldingAll() -> LeoFoldModel {
        LeoFoldModel(ranges: ranges)
    }

    /// The innermost range (latest header) that holds `line` and passes `isCandidate`.
    private func innermost(holding line: Int, where isCandidate: (LeoFoldRange) -> Bool) -> LeoFoldRange? {
        ranges.last { $0.startLine <= line && $0.contains(line: line) && isCandidate($0) }
    }

    // MARK: - Changes

    /// The model after `edit`, made to the text `lines` indexes: each range
    /// and fold follows its text. A range goes (with its fold) when the edit
    /// removes or merges its header or closing line, or leaves it no body.
    ///
    /// A folded range moves exactly as the projection's inline range does
    /// (`LeoTextProjection.applying`), so the two never disagree: the fold
    /// goes, keeping its range, when `LeoLineShift.detachesHost` says the
    /// header lost its place (Return at its end); it follows its text
    /// otherwise, so a Return inside the header leaves the fold on the tail.
    ///
    /// An edit that keeps every line's number (typing within a line: what a keystroke at hundreds of
    /// carets is) changes nothing, so it returns `self` without visiting the ranges; the full mapping
    /// below is for every other edit.
    public func applying(_ edit: LeoLineEdit, in lines: LeoLineIndex) -> LeoFoldModel {
        guard !ranges.isEmpty else { return self }
        let shift = LeoLineShift(edit, in: lines)
        return shift.keepsLineNumbers ? self : applied(shift, edit, in: lines)
    }

    /// `applying` without its fast path: every range is mapped. The tests hold the two equal.
    func appliedInFull(_ edit: LeoLineEdit, in lines: LeoLineIndex) -> LeoFoldModel {
        guard !ranges.isEmpty else { return self }
        return applied(LeoLineShift(edit, in: lines), edit, in: lines)
    }

    private func applied(_ shift: LeoLineShift, _ edit: LeoLineEdit, in lines: LeoLineIndex) -> LeoFoldModel {
        var movedFolds = Set<Int>()
        let moved = ranges.compactMap { range -> LeoFoldRange? in
            if folded.contains(range.startLine), !shift.detachesHost(range.startLine, by: edit, in: lines) {
                guard let hidden = shift.range(range.hiddenLines) else { return nil }
                let start = hidden.lowerBound - 1
                movedFolds.insert(start)
                return LeoFoldRange(
                    startLine: start, endLine: range.hidesClosingLine ? hidden.upperBound - 1 : hidden.upperBound,
                    hidesClosingLine: range.hidesClosingLine, closesWithDelimiters: range.closesWithDelimiters
                )
            }
            guard let start = shift.range(range.startLine..<(range.startLine + 1))?.lowerBound,
                  let end = shift.range(range.endLine..<(range.endLine + 1))?.lowerBound
            else { return nil }
            return LeoFoldRange(
                startLine: start, endLine: end, hidesClosingLine: range.hidesClosingLine,
                closesWithDelimiters: range.closesWithDelimiters
            )
        }
        return LeoFoldModel(ranges: moved, folded: movedFolds)
    }

    /// The model for freshly parsed `newRanges`: a fold stays when a range
    /// still starts on its header line, and new ranges start unfolded.
    public func reconciled(with newRanges: [LeoFoldRange]) -> LeoFoldModel {
        LeoFoldModel(ranges: newRanges, folded: folded)
    }

    /// The folded ranges `projection` does not hide (no hidden range of it holds all their lines): the
    /// folds a view dropped (their header was split off, an edit emptied them), which then open. Folds
    /// inside an outer folded range count as hidden by it.
    public func foldedRangesNotHidden(by projection: LeoTextProjection) -> [LeoFoldRange] {
        ranges.filter { folded.contains($0.startLine) }.filter { range in
            let lines = range.hiddenLines
            return !projection.hiddenRanges(intersecting: lines.lowerBound...(lines.upperBound - 1))
                .contains { $0.lines.lowerBound <= lines.lowerBound && lines.upperBound <= $0.lines.upperBound }
        }
    }

    // MARK: - Projection

    /// The inline projection of the outermost folded ranges. Hidden lines
    /// vanish into the header's row, whose fragment draws the placeholder.
    public func projection(labels: LeoFoldLabels = .standard) -> LeoTextProjection {
        var hiddenUpTo = 0
        var elements: [LeoTextProjection.Element] = []
        for range in ranges where folded.contains(range.startLine) {
            let lines = range.hiddenLines
            // Inside an outer fold already: its own range hides these.
            guard lines.lowerBound >= hiddenUpTo else { continue }
            hiddenUpTo = lines.upperBound
            elements.append(.hidden(lines: lines, placeholder: labels.placeholder(range.bodyLineCount), presentation: .inline))
        }
        return LeoTextProjection(elements)
    }

    // MARK: - Normalising

    /// Foldable ranges sorted by header, the outermost of any sharing one.
    private static func normalised(_ ranges: [LeoFoldRange]) -> [LeoFoldRange] {
        let sorted = ranges.filter(\.isFoldable).sorted { ($0.startLine, -$0.endLine) < ($1.startLine, -$1.endLine) }
        return sorted.reduce(into: []) { result, range in
            if result.last?.startLine != range.startLine { result.append(range) }
        }
    }
}
