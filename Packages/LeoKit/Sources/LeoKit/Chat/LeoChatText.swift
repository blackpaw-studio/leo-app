import Foundation

/// Chat message text as an `AttributedString`: inline Markdown, plus bare URLs
/// turned into links. Shared so the Mac and iOS bubbles agree on what is a link.
public enum LeoChatText {
    /// The only schemes a chat message may link to. Anything else (`file:`,
    /// `javascript:`, …) renders as plain text.
    static var allowedSchemes: Set<String> { LeoMarkdownLinkPolicy.schemes }

    /// Built once: rows re-render on every pane-model change.
    static let linkDetector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue)

    public static func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let parsed = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        return autolinked(strippingDisallowedLinks(parsed))
    }

    static func isAllowed(_ url: URL) -> Bool { LeoMarkdownLinkPolicy.allows(url) }

    /// Disallowed links lose their target. Images are never loaded in chat:
    /// an allowed image becomes a link on its alt text instead.
    private static func strippingDisallowedLinks(_ source: AttributedString) -> AttributedString {
        var result = source
        for run in source.runs {
            if let url = run.link, !isAllowed(url) { result[run.range].link = nil }
            if let image = run.imageURL, run.link == nil, isAllowed(image) { result[run.range].link = image }
        }
        return result
    }

    private static func autolinked(_ source: AttributedString) -> AttributedString {
        let plain = String(source.characters)
        guard let detector = linkDetector else { return source }
        var result = source
        let whole = NSRange(plain.startIndex..., in: plain)
        // Matches arrive in order and never overlap, so each position is
        // reached from the previous one: the scan stays linear in the text
        // instead of re-measuring every offset from the start.
        var stringCursor = plain.startIndex
        var attributedCursor = source.startIndex
        for match in detector.matches(in: plain, options: [], range: whole) {
            guard let url = match.url, isAllowed(url), let stringRange = Range(match.range, in: plain),
                  stringRange.lowerBound >= stringCursor else { continue }
            let lower = source.index(
                attributedCursor, offsetByCharacters: plain.distance(from: stringCursor, to: stringRange.lowerBound))
            let upper = source.index(
                lower, offsetByCharacters: plain.distance(from: stringRange.lowerBound, to: stringRange.upperBound))
            stringCursor = stringRange.upperBound
            attributedCursor = upper
            let range = lower..<upper
            guard isLinkable(source[range]) else { continue }
            result[range].link = url
        }
        return result
    }

    /// A span is left alone when any of it is already a link or inline code.
    private static func isLinkable(_ slice: AttributedSubstring) -> Bool {
        !slice.runs.contains { run in
            run.link != nil || run.inlinePresentationIntent?.contains(.code) == true
        }
    }
}
