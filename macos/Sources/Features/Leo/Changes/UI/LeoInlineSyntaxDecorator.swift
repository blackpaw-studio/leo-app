import AppKit
import LeoKit

/// Colours the inline diff's lines from the version each belongs to: a removed
/// line as the old text is highlighted, a context or added line as the new
/// one is. The interleaved text is never parsed itself, where a removed `"""`
/// beside the added line would flip the string state for the rest of the file.
@MainActor
final class LeoInlineSyntaxDecorator: LeoParagraphDecorator {
    private(set) var lines: [LeoInlineDiffDocument.Line] = []
    private var oldBuffer: LeoEditorBuffer?
    private var newBuffer: LeoEditorBuffer?
    /// The inline text's line index.
    var lineIndex: () -> LeoLineIndex = { LeoLineIndex("") }

    func set(lines: [LeoInlineDiffDocument.Line], old: LeoEditorBuffer, new: LeoEditorBuffer) {
        self.lines = lines
        oldBuffer = old
        newBuffer = new
    }

    /// The buffer a line's text is of, and the line's range in it.
    private func source(ofLine line: Int) -> (buffer: LeoEditorBuffer, range: NSRange)? {
        guard lines.indices.contains(line) else { return nil }
        let entry = lines[line]
        let (buffer, number) = entry.kind == .removed ? (oldBuffer, entry.oldNumber) : (newBuffer, entry.newNumber)
        guard let buffer, let number, let range = buffer.lineIndex.range(ofLine: number - 1) else { return nil }
        return (buffer, NSRange(location: range.lowerBound, length: range.count))
    }

    /// The inline lines (0-based) whose text is `lines` of the old or new version.
    func inlineLines(ofSourceLines sourceLines: ClosedRange<Int>, in version: LeoSideBySideLayout.Side) -> [Int] {
        lines.indices.filter { index in
            let entry = lines[index]
            guard let number = version == .old ? (entry.kind == .removed ? entry.oldNumber : nil) : (entry.kind == .removed ? nil : entry.newNumber)
            else { return false }
            return sourceLines.contains(number - 1)
        }
    }

    func decorates(_ range: NSRange) -> Bool { !lines.isEmpty }

    func decorate(_ paragraph: NSMutableAttributedString, at range: NSRange) {
        guard let (buffer, source) = source(ofLine: lineIndex().line(at: range.location)) else { return }
        for span in buffer.syntaxDecorator.spans.spans(in: source) {
            let inside = NSIntersectionRange(span.range, source)
            let start = inside.location - source.location
            guard inside.length > 0, start < paragraph.length else { continue }
            paragraph.addAttribute(
                .foregroundColor, value: buffer.theme.color(for: span.token),
                range: NSRange(location: start, length: min(inside.length, paragraph.length - start)))
        }
    }

    /// The colour a character of a line is drawn in (nil: the plain colour).
    func color(ofLine line: Int, column: Int) -> NSColor? {
        guard let (buffer, source) = source(ofLine: line) else { return nil }
        let at = source.location + column
        return buffer.syntaxDecorator.spans.spans(in: source).first { NSLocationInRange(at, $0.range) }
            .map { buffer.theme.color(for: $0.token) }
    }
}
