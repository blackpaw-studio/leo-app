import AppKit
import LeoKit

/// How a match row reads in the Search navigator (mockup 04): the line, its leading whitespace
/// dropped and its start cut to a little context before the first match, each match marked.
/// While Replace has text, a match is struck in red and its replacement follows in green, as the
/// planner would write it for that match. A match past `LeoSearchCommand.maxColumns` shows as
/// "…match at column N" instead of the line (spec: long lines).
enum LeoSearchResultText {
    /// Characters of the line kept before the first match.
    static let leadingContext = 24
    static let ellipsis = "…"

    private static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)

    static func attributed(_ match: LeoSearchMatch, replacements: [String]?) -> NSAttributedString {
        let line = match.lineText as NSString
        let ranges = match.ranges.filter { $0.lowerBound >= 0 && $0.upperBound <= line.length && !$0.isEmpty }
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        guard let first = ranges.first else {
            return NSAttributedString(string: trimmed(line.substring(from: 0)), attributes: base)
        }
        if first.lowerBound >= LeoSearchCommand.maxColumns {
            return NSAttributedString(string: "\(ellipsis)match at column \(first.lowerBound + 1)", attributes: base)
        }
        let result = NSMutableAttributedString()
        let start = contextStart(in: line, before: first.lowerBound)
        let prefix = line.substring(with: NSRange(location: start, length: first.lowerBound - start))
        result.append(NSAttributedString(string: start > leadingWhitespace(of: line) ? ellipsis + prefix : prefix, attributes: base))
        var cursor = first.lowerBound
        for (index, range) in ranges.enumerated() where range.lowerBound >= cursor {
            result.append(NSAttributedString(
                string: line.substring(with: NSRange(location: cursor, length: range.lowerBound - cursor)), attributes: base))
            let matched = line.substring(with: NSRange(range))
            if let replacements {
                result.append(NSAttributedString(string: matched, attributes: base.merging(struck) { $1 }))
                let replacement = replacements.indices.contains(index) ? replacements[index] : (replacements.last ?? "")
                result.append(NSAttributedString(string: replacement, attributes: base.merging(added) { $1 }))
            } else {
                result.append(NSAttributedString(string: matched, attributes: base.merging(highlighted) { $1 }))
            }
            cursor = range.upperBound
        }
        result.append(NSAttributedString(string: line.substring(from: cursor), attributes: base))
        return result
    }

    /// What each of `match`'s ranges becomes: the planner's replacement where it plans one at the
    /// same range (captures expanded, case preserved), else the replacement as typed. Nil while
    /// the Replace field is empty: the row shows matches, not a preview.
    static func replacements(for match: LeoSearchMatch, input: LeoProjectSearchInput) -> [String]? {
        guard !input.replacement.isEmpty else { return nil }
        let plan = LeoReplacePlanner.plan(
            text: match.lineText, query: input.query, replacement: input.replacement, preserveCase: input.preserveCase)
        let edits = (try? plan.get()) ?? []
        let planned = Dictionary(edits.map { ($0.range, $0.replacement) }) { first, _ in first }
        return match.ranges.map { planned[$0] ?? input.replacement }
    }

    // MARK: Pieces

    private static var struck: [NSAttributedString.Key: Any] {
        [
            .foregroundColor: NSColor.labelColor,
            .strikethroughStyle: NSUnderlineStyle.single.rawValue,
            .strikethroughColor: NSColor.systemRed,
            .backgroundColor: NSColor.systemRed.withAlphaComponent(0.3),
        ]
    }

    private static var added: [NSAttributedString.Key: Any] {
        [.foregroundColor: NSColor.labelColor, .backgroundColor: NSColor.systemGreen.withAlphaComponent(0.3)]
    }

    private static var highlighted: [NSAttributedString.Key: Any] {
        [.foregroundColor: NSColor.labelColor, .backgroundColor: NSColor.findHighlightColor.withAlphaComponent(0.45)]
    }

    private static func leadingWhitespace(of line: NSString) -> Int {
        var index = 0
        while index < line.length, let scalar = UnicodeScalar(line.character(at: index)),
              CharacterSet.whitespaces.contains(scalar) {
            index += 1
        }
        return index
    }

    /// Where the shown text starts: after the leading whitespace, and no more than
    /// `leadingContext` characters before `matchStart`, never inside a surrogate pair.
    private static func contextStart(in line: NSString, before matchStart: Int) -> Int {
        var start = max(leadingWhitespace(of: line), matchStart - leadingContext)
        start = min(start, matchStart)
        if start > 0, start < line.length, UTF16.isTrailSurrogate(line.character(at: start)) { start += 1 }
        return min(start, matchStart)
    }

    private static func trimmed(_ text: String) -> String {
        String(text.drop { $0 == " " || $0 == "\t" })
    }
}
