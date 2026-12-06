import Foundation

/// What the find bar searches for: the text and the three toggles. Literal
/// unless `isRegex` (`.*`); case-insensitive unless `matchesCase` (`Aa`);
/// wrapped in `\b…\b` when `wholeWord` (`W`).
struct LeoFindQuery: Equatable, Sendable {
    var text = ""
    var isRegex = false
    var matchesCase = false
    var wholeWord = false

    /// The compiled expression; nil for an empty query. Throws for a regex
    /// that doesn't compile (the bar shows it as an error, not as no matches).
    func regularExpression() throws -> NSRegularExpression? {
        guard !text.isEmpty else { return nil }
        let core = isRegex ? text : NSRegularExpression.escapedPattern(for: text)
        let pattern = wholeWord ? "\\b(?:\(core))\\b" : core
        var options: NSRegularExpression.Options = []
        if !matchesCase { options.insert(.caseInsensitive) }
        if isRegex { options.insert(.anchorsMatchLines) }
        return try NSRegularExpression(pattern: pattern, options: options)
    }

    /// The replacement as an `NSRegularExpression` template: `$0`–`$9` and
    /// escapes only with `.*` on; literal otherwise (a `$` stays a `$`).
    func template(for replacement: String) -> String {
        isRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
    }
}
