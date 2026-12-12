import Foundation

/// Markdown reduced to plain text for places that cannot render it: inbox
/// rows, notification bodies, one-line previews. One line per block, list
/// items as "• ", tables as " · "-joined rows; code blocks and rules are dropped
/// unless nothing else is left.
public enum LeoMarkdownPlainText {
    private static let options = LeoMarkdownParser.Options(softBreaksAsLineBreaks: true, imagesAsLinks: false)

    public static func plain(_ markdown: String) -> String {
        let document = LeoMarkdownDocument.parse(markdown, options: options)
        guard !document.exceedsBudget else { return markdown }
        let text = lines(document.blocks).joined(separator: "\n")
        return text.isEmpty ? fallback(document, raw: markdown) : text
    }

    /// A message with nothing but code or rules still needs a preview: the
    /// first code line, else the text as typed.
    private static func fallback(_ document: LeoMarkdownDocument, raw: String) -> String {
        for case .code(_, let code) in document.blocks {
            let line = code.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty }
            if let line { return line }
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func lines(_ blocks: [LeoMarkdownBlock]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .paragraph(let runs), .heading(_, let runs): [text(runs)]
            case .list(let list): list.items.flatMap(item)
            case .quote(let inner): lines(inner)
            case .table(let table): ([table.header] + table.rows).map { $0.map(text).joined(separator: " · ") }
            case .code, .rule: []
            }
        }
    }

    /// The first line carries the bullet; later blocks in the item follow as they are.
    private static func item(_ blocks: [LeoMarkdownBlock]) -> [String] {
        let inner = lines(blocks)
        guard let first = inner.first else { return [] }
        return ["• " + first] + inner.dropFirst()
    }

    private static func text(_ runs: [LeoMarkdownRun]) -> String { runs.map(\.text).joined() }
}
