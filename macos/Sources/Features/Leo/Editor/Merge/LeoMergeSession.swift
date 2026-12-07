import Foundation
import LeoKit

/// The state of one merge: the diff3 chunks, which side each conflict took,
/// and the Result text with each chunk's lines tracked through edits.
///
/// Pure value logic, no TextKit. The Result starts as `text(choosing: [:])`,
/// which shows mine for every conflict, so a conflict counts as resolved only
/// once an arrow picked a side or an edit touched it: `canSave` stays false
/// until then, which is what makes the mine default safe.
///
/// The view feeds the user's Result edits to `apply(_:)`. `choose(_:for:)`
/// returns the edit the view must apply to the Result buffer (as one undoable
/// replacement); the session has already applied it, so it must not be fed
/// back through `apply(_:)`.
struct LeoMergeSession {
    typealias ConflictID = LeoMergeResult.ConflictID

    enum Side: Equatable { case mine, theirs }

    enum Resolution: Equatable { case mine, theirs, edited }

    let base: String
    let mine: String
    private(set) var theirs: String
    private let maxEditDistance: Int
    private var merge: LeoMergeResult
    /// The Result text.
    private(set) var text: String
    /// Conflicts an arrow or an edit has resolved; the rest are unchosen.
    private(set) var resolutions: [ConflictID: Resolution] = [:]
    /// The conflict chunk the previous/next buttons are on.
    private(set) var focusedConflictChunk: Int?
    private var lineIndex: LeoLineIndex
    /// Content-line boundaries of the chunks in `text`: chunk `k` is
    /// `boundaries[k]..<boundaries[k + 1]`. Tracked with `LeoLineShift`
    /// anchors, so they stay ordered and contiguous through any edit.
    private var boundaries: [Int]

    init(base: String, mine: String, theirs: String, maxEditDistance: Int = LeoLineDiff.defaultMaxEditDistance) throws {
        let merge = try LeoThreeWayMerge.merge(base: base, mine: mine, theirs: theirs, maxEditDistance: maxEditDistance)
        self.base = base
        self.mine = mine
        self.theirs = theirs
        self.maxEditDistance = maxEditDistance
        self.merge = merge
        let text = merge.text(choosing: [:])
        self.text = text
        lineIndex = LeoLineIndex(text)
        boundaries = Self.initialBoundaries(merge.chunks)
        focusedConflictChunk = Self.conflictChunkIndices(merge.chunks).first
    }

    // MARK: - Summary

    var chunks: [LeoMergeChunk] { merge.chunks }

    var conflicts: [ConflictID] { merge.conflicts }

    /// Whether the diff passed the edit-distance cap, so the whole file is one chunk.
    var isTooLarge: Bool { merge.isTooLarge }

    /// Every conflict has a side or an edit. Until then the Result still
    /// shows mine for the unchosen ones and must not be saved.
    var canSave: Bool { unresolvedCount == 0 }

    /// Chunks that merged with no input.
    var autoMergedCount: Int {
        chunks.filter { chunk in
            switch chunk.kind {
            case .mine, .theirs, .both: true
            case .unchanged, .conflict: false
            }
        }.count
    }

    var unresolvedCount: Int { conflicts.count - resolutions.count }

    /// "N changes merged automatically · M conflicts left".
    var summary: String {
        let merged = autoMergedCount
        let left = unresolvedCount
        return "\(merged) \(merged == 1 ? "change" : "changes") merged automatically · \(left) \(left == 1 ? "conflict" : "conflicts") left"
    }

    /// The Result's note for a chunk, or nil for unchanged lines.
    func label(forChunk index: Int) -> String? {
        guard chunks.indices.contains(index) else { return nil }
        switch chunks[index].kind {
        case .unchanged: return nil
        case .mine: return "yours · merged automatically"
        case .theirs: return "agent's · merged automatically"
        case .both: return "same change on both sides · merged automatically"
        case .conflict(let id):
            let name = "conflict \(id.index + 1)"
            switch resolutions[id] {
            case nil: return "\(name) · not chosen yet, yours shown"
            case .mine: return "\(name) · your side chosen"
            case .theirs: return "\(name) · agent's side chosen"
            case .edited: return "\(name) · edited"
            }
        }
    }

    // MARK: - Layout input

    /// Each chunk's content lines in agent's, yours and the Result.
    var extents: [LeoMergeLayout.Extent] {
        chunks.enumerated().map { index, chunk in
            LeoMergeLayout.Extent(theirs: chunk.theirs, mine: chunk.mine, result: boundaries[index]..<boundaries[index + 1])
        }
    }

    // MARK: - Navigation

    /// "Conflict N of M" for the focused conflict.
    var conflictPosition: (number: Int, total: Int)? {
        let indices = Self.conflictChunkIndices(chunks)
        guard let focused = focusedConflictChunk, let position = indices.firstIndex(of: focused) else { return nil }
        return (position + 1, indices.count)
    }

    mutating func selectNextConflict() { moveFocus(by: 1) }

    mutating func selectPreviousConflict() { moveFocus(by: -1) }

    private mutating func moveFocus(by step: Int) {
        let indices = Self.conflictChunkIndices(chunks)
        guard !indices.isEmpty else { return }
        let current = focusedConflictChunk.flatMap(indices.firstIndex(of:)) ?? (step > 0 ? -1 : 0)
        focusedConflictChunk = indices[(current + step + indices.count) % indices.count]
    }

    // MARK: - Changes

    /// Applies a user edit to the Result (UTF-16 range, as the buffer reports
    /// it). A conflict chunk the edit touches becomes `.edited`.
    mutating func apply(_ edit: LeoLineEdit) {
        let lower = min(max(edit.range.lowerBound, 0), lineIndex.length)
        let upper = min(max(edit.range.upperBound, lower), lineIndex.length)
        guard lower < upper || !edit.replacement.isEmpty else { return }
        let clamped = LeoLineEdit(range: lower..<upper, replacement: edit.replacement)
        let shift = LeoLineShift(clamped, in: lineIndex)
        for (index, chunk) in chunks.enumerated() {
            if case .conflict(let id) = chunk.kind, shift.touches(boundaries[index]..<boundaries[index + 1]) {
                resolutions[id] = .edited
            }
        }
        boundaries = boundaries.map(shift.anchor)
        replace(clamped)
    }

    /// Takes `side` for the conflict: its lines replace the chunk's current
    /// Result lines, whatever the user typed in them. The lines are sliced
    /// from `text(choosing:)` (never from mine's raw text) so line endings and
    /// the final newline follow the merge's rules. Returns the replacement the
    /// Result buffer must make.
    mutating func choose(_ side: Side, for id: ConflictID) -> LeoLineEdit {
        guard let chunkIndex = chunks.firstIndex(where: { $0.kind == .conflict(id) }) else {
            return LeoLineEdit(range: 0..<0, replacement: "")
        }
        var sides = resolutions.compactMapValues { resolution -> Side? in
            switch resolution {
            case .mine: .mine
            case .theirs: .theirs
            case .edited: nil
            }
        }
        sides[id] = side
        let rendered = merge.text(choosing: sides.mapValues { $0 == .theirs ? .theirs : .mine })
        let renderedIndex = LeoLineIndex(rendered)
        let counts = chunks.map { chunk -> Int in
            if case .conflict(let other) = chunk.kind { return Self.lineCount(of: chunk, taking: sides[other]) }
            return Self.lineCount(of: chunk, taking: nil)
        }
        let firstLine = counts[..<chunkIndex].reduce(0, +)
        let slice = NSRange(
            location: Self.offset(ofLine: firstLine, in: renderedIndex),
            length: Self.offset(ofLine: firstLine + counts[chunkIndex], in: renderedIndex) - Self.offset(ofLine: firstLine, in: renderedIndex))
        let renderedText = rendered as NSString
        var replacement = renderedText.substring(with: slice)
        var lower = Self.offset(ofLine: boundaries[chunkIndex], in: lineIndex)
        let upper = Self.offset(ofLine: boundaries[chunkIndex + 1], in: lineIndex)
        let current = text as NSString
        if lower == current.length, lower > 0, !replacement.isEmpty, !text.hasSuffix("\n") {
            // The Result ended without a newline; the lines now follow it.
            replacement = Self.terminator(before: slice.location, in: renderedText) + replacement
        } else if replacement.isEmpty, upper == current.length, lower > 0, slice.location + slice.length == renderedText.length,
                  !rendered.hasSuffix("\n"), text.hasSuffix("\n") {
            // The merge now ends on an earlier line without a newline.
            lower -= Self.terminator(before: lower, in: current).utf16.count
        }
        let edit = LeoLineEdit(range: lower..<upper, replacement: replacement)
        let oldLines = boundaries[chunkIndex]..<boundaries[chunkIndex + 1]
        replace(edit)
        let delta = counts[chunkIndex] - oldLines.count
        boundaries = boundaries.enumerated().map { $0.offset > chunkIndex ? $0.element + delta : $0.element }
        normalizeBoundaries()
        resolutions[id] = side == .mine ? .mine : .theirs
        return edit
    }

    /// The agent's file changed again: re-merges against the same base and
    /// yours, and discards every choice and Result edit. Throws (changing
    /// nothing) only if the task is cancelled while diffing.
    mutating func update(theirs: String) throws {
        self = try LeoMergeSession(base: base, mine: mine, theirs: theirs, maxEditDistance: maxEditDistance)
    }

    // MARK: - Text and boundaries

    private mutating func replace(_ edit: LeoLineEdit) {
        text = (text as NSString).replacingCharacters(
            in: NSRange(location: edit.range.lowerBound, length: edit.range.count), with: edit.replacement)
        lineIndex = lineIndex.applying(edit)
        normalizeBoundaries()
    }

    /// Keeps the boundaries ordered and inside the text, the last at its end.
    private mutating func normalizeBoundaries() {
        let end = Self.contentLineCount(lineIndex)
        var previous = 0
        boundaries = boundaries.enumerated().map { index, boundary in
            previous = index == boundaries.count - 1 ? end : max(previous, min(boundary, end))
            return previous
        }
    }

    private static func initialBoundaries(_ chunks: [LeoMergeChunk]) -> [Int] {
        chunks.reduce(into: [0]) { boundaries, chunk in
            boundaries.append(boundaries.last! + lineCount(of: chunk, taking: nil))
        }
    }

    /// The lines a chunk contributes to the Result: mine's unless it is
    /// theirs' own change or an unresolved conflict that took theirs.
    private static func lineCount(of chunk: LeoMergeChunk, taking side: Side?) -> Int {
        switch chunk.kind {
        case .unchanged, .both, .mine: chunk.mine.count
        case .theirs: chunk.theirs.count
        case .conflict: side == .theirs ? chunk.theirs.count : chunk.mine.count
        }
    }

    private static func conflictChunkIndices(_ chunks: [LeoMergeChunk]) -> [Int] {
        chunks.indices.filter { if case .conflict = chunks[$0].kind { true } else { false } }
    }

    /// Lines with text: the empty line after a final newline is not one.
    private static func contentLineCount(_ index: LeoLineIndex) -> Int {
        index.range(ofLine: index.lineCount - 1)?.isEmpty == true ? index.lineCount - 1 : index.lineCount
    }

    private static func offset(ofLine line: Int, in index: LeoLineIndex) -> Int {
        index.range(ofLine: line)?.lowerBound ?? index.length
    }

    /// The line break that ends the line before `offset`.
    private static func terminator(before offset: Int, in text: NSString) -> String {
        offset >= 2 && text.substring(with: NSRange(location: offset - 2, length: 2)) == "\r\n" ? "\r\n" : "\n"
    }
}
