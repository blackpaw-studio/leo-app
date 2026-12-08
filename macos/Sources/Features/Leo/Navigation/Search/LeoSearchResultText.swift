import AppKit
import LeoKit

/// How a match row reads in the Search navigator (mockup 04): the line from about one token
/// before the first match ("…restore: "), each match marked. In a narrow row the lead shrinks so
/// the whole first match and the start of its replacement stay in view.
/// While Replace has text, a match is struck in red and its replacement follows in green, as the
/// planner would write it for that match. A match past `LeoSearchCommand.maxColumns` shows as
/// "…match at column N" instead of the line (spec: long lines).
enum LeoSearchResultText {
    /// Characters of the line kept before the first match, at most: the token before it.
    static let maxLead = 16
    /// Characters of the first replacement a narrow row keeps in view after the match.
    static let replacementPeek = 4
    static let ellipsis = "…"

    static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)

    /// How many characters of `font` fit in `width`.
    static func columns(fitting width: CGFloat) -> Int {
        let character = ("M" as NSString).size(withAttributes: [.font: font]).width
        return character > 0 ? max(0, Int(width / character)) : 0
    }

    /// The row's text; `columns`, when known, is how many characters its row shows.
    static func attributed(_ match: LeoSearchMatch, replacements: [String]?, columns: Int? = nil) -> NSAttributedString {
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
        let peek = min(replacementPeek, replacements?.first?.utf16.count ?? 0)
        let room = columns.map { $0 - ellipsis.utf16.count - first.count - peek } ?? maxLead
        let start = contextStart(in: line, before: first.lowerBound, lead: max(0, min(maxLead, room)))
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

    /// How long a row may spend planning its preview. Rows plan on the main actor as they scroll
    /// into view, so a catastrophic regex must not hold the UI.
    static let planBudget: Duration = .milliseconds(20)

    /// What each of `match`'s ranges becomes: the planner's replacement where it plans one at the
    /// same range (captures expanded, case preserved), else the replacement as typed. Nil while
    /// the Replace field is empty (the row shows matches, not a preview) and when planning ran
    /// past `planBudget` (the row shows a plain match).
    static func replacements(
        for match: LeoSearchMatch, input: LeoProjectSearchInput,
        now: @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) -> [String]? {
        guard !input.replacement.isEmpty else { return nil }
        let deadline = now() + planBudget
        let plan = LeoReplacePlanner.plan(
            text: match.lineText, query: input.query, replacement: input.replacement, preserveCase: input.preserveCase,
            shouldStop: { now() >= deadline })
        if case .failure(.cancelled) = plan { return nil }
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

    /// Where the shown text starts: at the token before `matchStart` (back over the separators
    /// before the match, then the word before them), after the leading whitespace, at most `lead`
    /// characters back, and never inside a surrogate pair.
    private static func contextStart(in line: NSString, before matchStart: Int, lead: Int) -> Int {
        let limit = min(matchStart, max(leadingWhitespace(of: line), matchStart - lead))
        var start = matchStart
        while start > limit, !isWordCharacter(line.character(at: start - 1)) { start -= 1 }
        while start > limit, isWordCharacter(line.character(at: start - 1)) { start -= 1 }
        if start > 0, start < matchStart, UTF16.isTrailSurrogate(line.character(at: start)) { start += 1 }
        return start
    }

    private static func isWordCharacter(_ unit: unichar) -> Bool {
        guard let scalar = UnicodeScalar(unit) else { return true }
        return scalar == "_" || CharacterSet.alphanumerics.contains(scalar)
    }

    private static func trimmed(_ text: String) -> String {
        String(text.drop { $0 == " " || $0 == "\t" })
    }
}
