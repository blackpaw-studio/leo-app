import Foundation

/// One replacement in a file: `range` is a UTF-16 offset range into the whole text the plan was
/// made from (ready for `NSRange`), and `replacement` is the final text, templates expanded.
public struct LeoReplaceEdit: Sendable, Equatable {
    public let range: Range<Int>
    public let replacement: String

    public init(range: Range<Int>, replacement: String) {
        self.range = range
        self.replacement = replacement
    }
}

public enum LeoReplaceError: Error, Sendable, Equatable {
    /// The pattern compiles for rg but not for ICU; carries ICU's message.
    case patternDoesNotCompile(String)
    /// `shouldStop` answered true before the plan finished.
    case cancelled
}

/// Decides exactly what Replace writes. rg finds results; this, run on the real content, decides
/// what changes (spec: the two regex dialects differ, so counts come from here).
///
/// Semantics, chosen so that line endings can never be changed and so results follow rg:
/// - Matching is line by line. `\n`, `\r\n` and a lone `\r` end a line and are never part of a
///   match, so no pattern can join, split or rewrite a line ending (`\s+$` keeps a CRLF intact).
///   A final line ending does not start another, empty line. `^`/`$` match at line bounds, and
///   lookarounds and `\b` can't see past the line.
/// - Matches are leftmost-first and never overlap. Empty matches count (`^` inserts at each line
///   start), except one right after the previous match, as in rg: `.*` replaces a line once.
/// - Literal mode (`.*` off) escapes the pattern and writes the replacement exactly as typed.
/// - Whole word follows rg's `-w`: the match must not touch a word character on either side
///   (`(?<!\w)(?:…)(?!\w)`), so `-x-` still matches between spaces.
/// - Regex replacements: `$0`–`$9`, `$$` and VS Code's backslash escapes; see `LeoReplaceTemplate`.
/// - ICU matches code points as stored: it doesn't normalise, so "é" precomposed doesn't match
///   "e" + U+0301, and a match on "e" there leaves the accent on the replacement.
/// - Preserve case: see `LeoReplaceCase`.
public enum LeoReplacePlanner {
    /// The edits that replacing `query` with `replacement` makes in `text`, in ascending order.
    /// An empty pattern plans nothing.
    ///
    /// `shouldStop` is asked before each line and while ICU works inside a match (it calls back
    /// during catastrophic backtracking too); once it answers true the plan ends with `.cancelled`.
    /// Callers wire `Task.isCancelled` and a deadline into it.
    public static func plan(
        text: String, query: LeoSearchQuery, replacement: String, preserveCase: Bool,
        shouldStop: @Sendable () -> Bool = { false }
    ) -> Result<[LeoReplaceEdit], LeoReplaceError> {
        let regex: NSRegularExpression?
        do {
            regex = try compile(query)
        } catch {
            return .failure(error)
        }
        guard let regex else { return .success([]) }
        let template = query.isRegex ? LeoReplaceTemplate(regex: replacement) : LeoReplaceTemplate(literal: replacement)
        // A real NSString, made once: matching a native Swift string per line bridges it per call.
        let nsText = NSString(string: text)
        var edits: [LeoReplaceEdit] = []
        for line in lineContentRanges(of: text) {
            guard !shouldStop(),
                  let lineMatches = matches(of: regex, in: nsText, line: line, shouldStop: shouldStop)
            else { return .failure(.cancelled) }
            edits += lineMatches.map { match in
                var newText = template.expand(match, in: nsText)
                if preserveCase {
                    newText = LeoReplaceCase.apply(of: nsText.substring(with: match.range), to: newText)
                }
                let start = match.range.location
                return LeoReplaceEdit(range: start..<(start + match.range.length), replacement: newText)
            }
        }
        return .success(edits)
    }

    /// False when ICU can't compile the pattern, so replace must be disabled ("This pattern works
    /// for search but not for replace (ICU regex)"). Literal patterns always compile.
    public static func canReplace(_ query: LeoSearchQuery) -> Bool {
        (try? compile(query)) != nil
    }

    /// `text` with `edits` applied, or nil when the edits don't fit it: out of order, overlapping,
    /// out of bounds, or with an edge inside a surrogate pair. Pass the edits `plan` made for this
    /// exact text.
    public static func apply(_ edits: [LeoReplaceEdit], to text: String) -> String? {
        let nsText = text as NSString
        var pieces: [String] = []
        var cursor = 0
        for edit in edits {
            guard edit.range.lowerBound >= cursor, edit.range.upperBound <= nsText.length,
                  isCharacterBoundary(edit.range.lowerBound, in: nsText),
                  isCharacterBoundary(edit.range.upperBound, in: nsText)
            else { return nil }
            pieces.append(nsText.substring(with: NSRange(location: cursor, length: edit.range.lowerBound - cursor)))
            pieces.append(edit.replacement)
            cursor = edit.range.upperBound
        }
        pieces.append(nsText.substring(from: cursor))
        return pieces.joined()
    }

    // MARK: Compiling

    /// nil for an empty pattern. The raw pattern is compiled on its own first, so wrapping it for
    /// whole word can never make an unbalanced pattern (`a)|(b`) compile into something else.
    private static func compile(_ query: LeoSearchQuery) throws(LeoReplaceError) -> NSRegularExpression? {
        guard !query.pattern.isEmpty else { return nil }
        var options: NSRegularExpression.Options = [.useUnixLineSeparators]
        if !query.matchCase { options.insert(.caseInsensitive) }
        let core = query.isRegex ? query.pattern : NSRegularExpression.escapedPattern(for: query.pattern)
        let regex = try regularExpression(core, options: options)
        guard query.wholeWord else { return regex }
        return try regularExpression(#"(?<!\w)(?:"# + core + #")(?!\w)"#, options: options)
    }

    private static func regularExpression(
        _ pattern: String, options: NSRegularExpression.Options
    ) throws(LeoReplaceError) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            throw .patternDoesNotCompile(error.localizedDescription)
        }
    }

    // MARK: Matching

    /// The UTF-16 range of each line's content, line endings excluded.
    static func lineContentRanges(of text: String) -> [NSRange] {
        let carriageReturn = UInt16(UInt8(ascii: "\r"))
        let lineFeed = UInt16(UInt8(ascii: "\n"))
        var ranges: [NSRange] = []
        var start = 0
        var offset = 0
        var units = text.utf16.makeIterator()
        var pending = units.next()
        while let unit = pending {
            pending = units.next()
            if unit == lineFeed || unit == carriageReturn {
                ranges.append(NSRange(location: start, length: offset - start))
                if unit == carriageReturn, pending == lineFeed {
                    pending = units.next()
                    offset += 1
                }
                start = offset + 1
            }
            offset += 1
        }
        if start < offset { ranges.append(NSRange(location: start, length: offset - start)) }
        return ranges
    }

    /// Matches inside one line, bounds opaque and anchoring, skipping an empty match that sits
    /// right where the previous match ended. nil when `shouldStop` ended the search.
    private static func matches(
        of regex: NSRegularExpression, in text: NSString, line: NSRange, shouldStop: () -> Bool
    ) -> [NSTextCheckingResult]? {
        var kept: [NSTextCheckingResult] = []
        var previousEnd: Int?
        var stopped = false
        regex.enumerateMatches(in: text as String, options: .reportProgress, range: line) { match, _, stop in
            if shouldStop() {
                stopped = true
                stop.pointee = true
                return
            }
            guard let match else { return }
            if match.range.length == 0, match.range.location == previousEnd { return }
            kept.append(match)
            previousEnd = NSMaxRange(match.range)
        }
        return stopped ? nil : kept
    }

    private static func isCharacterBoundary(_ offset: Int, in text: NSString) -> Bool {
        guard offset > 0, offset < text.length else { return true }
        return !(UTF16.isLeadSurrogate(text.character(at: offset - 1))
            && UTF16.isTrailSurrogate(text.character(at: offset)))
    }
}
