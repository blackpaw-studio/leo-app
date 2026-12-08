import Foundation

/// A replacement string parsed once into literal text and group references.
struct LeoReplaceTemplate {
    private enum Segment {
        case text(String)
        /// `$n`; `fallback` is written when the pattern has no group `n`.
        case group(Int, fallback: String)
    }

    private let segments: [Segment]

    /// Written exactly as typed.
    init(literal: String) {
        segments = [.text(literal)]
    }

    /// Regex-mode rules, as VS Code's:
    /// - `$0`–`$9` insert that group (one digit: `$10` is group 1 then "0"); a group that didn't
    ///   take part inserts nothing, and a number past the last group stays literal (`$5`).
    /// - `$$` is a literal `$`, so `$$1` writes "$1". Any other `$` is written as typed.
    /// - `\\` is one backslash, `\$` a literal `$`, `\n` a newline and `\t` a tab.
    /// - Any other backslash is written as typed with what follows it, so `C:\Users` stays
    ///   `C:\Users`; a trailing backslash stays too. (`C:\temp\new` has a tab and a newline.)
    init(regex template: String) {
        var segments: [Segment] = []
        var text = ""
        let characters = Array(template)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            index += 1
            switch (character, next) {
            case let ("\\", escaped?):
                text += Self.escape(escaped)
                index += Self.escapes.keys.contains(escaped) ? 1 : 0
            case ("$", "$"):
                text.append("$")
                index += 1
            case let ("$", digitCharacter?):
                guard let digit = Self.digit(digitCharacter) else {
                    // A lone `$`; the next character is read on its own next time round.
                    text.append("$")
                    continue
                }
                if !text.isEmpty { segments.append(.text(text)) }
                text = ""
                segments.append(.group(digit, fallback: "$\(digitCharacter)"))
                index += 1
            default:
                text.append(character)
            }
        }
        if !text.isEmpty { segments.append(.text(text)) }
        self.segments = segments
    }

    func expand(_ match: NSTextCheckingResult, in text: NSString) -> String {
        segments.map { segment in
            switch segment {
            case let .text(literal):
                return literal
            case let .group(index, fallback):
                guard index < match.numberOfRanges else { return fallback }
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : text.substring(with: range)
            }
        }.joined()
    }

    /// What `\` followed by each special character writes.
    private static let escapes: [Character: String] = ["\\": "\\", "$": "$", "n": "\n", "t": "\t"]

    /// What `\` plus `character` writes: the escape's meaning, or else the backslash alone, as
    /// typed, with `character` then read on its own.
    private static func escape(_ character: Character) -> String {
        escapes[character] ?? "\\"
    }

    private static func digit(_ character: Character) -> Int? {
        guard character.isASCII, let value = character.wholeNumberValue else { return nil }
        return value
    }
}

/// Preserve case: the replacement follows the matched text's case pattern.
///
/// Only cased characters of the match count (digits, `_` and punctuation are ignored):
/// - all lowercase → the replacement lowercased ("foo" → "barbaz");
/// - first uppercase, the rest lowercase, including a single capital ("Foo", "A") → the
///   replacement's first cased character title-cased, the rest as typed ("BarBaz");
/// - all uppercase with two or more cased characters → the replacement uppercased;
/// - anything else (mixed like "fooBar", title-case digraphs, nothing cased) → as typed.
/// Mappings are full Unicode and locale-independent: "maße" uppercases to "MASSE", "ß" title-cases
/// to "Ss", "ǆ" to "ǅ", and "İ" lowercases to "i" + U+0307 (no Turkish rules).
enum LeoReplaceCase {
    static func apply(of matched: String, to replacement: String) -> String {
        let cased = matched.filter(\.isCased)
        guard let first = cased.first else { return replacement }
        let rest = cased.dropFirst()
        if cased.allSatisfy(\.isLowercase) { return replacement.lowercased() }
        if first.isUppercase, rest.allSatisfy(\.isLowercase) { return titleCasingFirstCased(replacement) }
        if cased.count >= 2, cased.allSatisfy(\.isUppercase) { return replacement.uppercased() }
        return replacement
    }

    private static func titleCasingFirstCased(_ text: String) -> String {
        guard let index = text.firstIndex(where: \.isCased) else { return text }
        let scalars = text[index].unicodeScalars
        guard let head = scalars.first else { return text }
        let titled = head.properties.titlecaseMapping + String(String.UnicodeScalarView(scalars.dropFirst()))
        return String(text[..<index]) + titled + String(text[text.index(after: index)...])
    }
}
