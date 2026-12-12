import Foundation

/// What a chat bubble renders for one message: either today's single
/// attributed text (no block syntax, or too big to be worth blocks), or the
/// parsed block document with chat's link policy already applied.
public enum LeoChatMarkdownContent: Equatable, Sendable {
    case inline(AttributedString)
    case blocks(LeoMarkdownDocument)
}

public enum LeoChatMarkdown {
    private static let parseOptions = LeoMarkdownParser.Options(softBreaksAsLineBreaks: true, imagesAsLinks: true)

    public static func content(_ text: String) -> LeoChatMarkdownContent {
        let document = LeoMarkdownDocument.parse(text, options: parseOptions)
        guard hasBlockSyntax(document), !document.exceeds(LeoMarkdownDocument.chatBudget) else {
            return .inline(LeoChatText.attributed(text))
        }
        return .blocks(LeoMarkdownDocument(blocks: document.blocks.map(prepared)))
    }

    private static func hasBlockSyntax(_ document: LeoMarkdownDocument) -> Bool {
        document.blocks.contains { if case .paragraph = $0 { false } else { true } }
    }

    // MARK: Run preparation

    private static func prepared(_ block: LeoMarkdownBlock) -> LeoMarkdownBlock {
        switch block {
        case .paragraph(let runs): .paragraph(autolinked(runs))
        case .heading(let level, let runs): .heading(level: level, autolinked(runs))
        case .list(let list):
            .list(LeoMarkdownList(isOrdered: list.isOrdered, start: list.start, items: list.items.map(preparedItem)))
        case .quote(let inner): .quote(inner.map(prepared))
        case .table(let table):
            .table(LeoMarkdownTable(
                alignments: table.alignments,
                header: table.header.map(autolinked),
                rows: table.rows.map { $0.map(autolinked) }))
        case .code, .rule: block
        }
    }

    /// A list item's first paragraph may open with a task marker.
    private static func preparedItem(_ item: [LeoMarkdownBlock]) -> [LeoMarkdownBlock] {
        guard case .paragraph(let runs)? = item.first else { return item.map(prepared) }
        return [.paragraph(autolinked(withTaskGlyph(runs)))] + item.dropFirst().map(prepared)
    }

    private static let taskMarkers: [(prefix: String, glyph: String)] = [
        ("[ ] ", "☐ "), ("[x] ", "☑ "), ("[X] ", "☑ "),
    ]

    /// Whether a list item opens with a task checkbox, which then stands in for the bullet.
    public static func isTaskItem(_ item: [LeoMarkdownBlock]) -> Bool {
        guard case .paragraph(let runs)? = item.first, let first = runs.first?.text else { return false }
        return taskMarkers.contains { first.hasPrefix($0.glyph) }
    }

    private static func withTaskGlyph(_ runs: [LeoMarkdownRun]) -> [LeoMarkdownRun] {
        guard let first = runs.first, first.traits.isEmpty, first.link == nil,
              let marker = taskMarkers.first(where: { first.text.hasPrefix($0.prefix) }) else { return runs }
        let rewritten = LeoMarkdownRun(text: marker.glyph + first.text.dropFirst(marker.prefix.count))
        return [rewritten] + runs.dropFirst()
    }

    /// Bare URLs inside plain runs become links; code and existing links are left alone.
    private static func autolinked(_ runs: [LeoMarkdownRun]) -> [LeoMarkdownRun] {
        withoutTrailingNewlines(runs).flatMap { run -> [LeoMarkdownRun] in
            guard run.link == nil, !run.traits.contains(.code), !run.traits.contains(.image) else { return [run] }
            return split(run)
        }
    }

    /// Raw HTML blocks arrive with their closing newline, which would show as a blank line.
    private static func withoutTrailingNewlines(_ runs: [LeoMarkdownRun]) -> [LeoMarkdownRun] {
        guard let last = runs.last, last.text.hasSuffix("\n"), last.text != "\n" || runs.count > 1 else { return runs }
        let trimmed = String(last.text.reversed().drop { $0 == "\n" }.reversed())
        let head = runs.dropLast()
        return trimmed.isEmpty
            ? withoutTrailingNewlines(Array(head))
            : head + [LeoMarkdownRun(text: trimmed, traits: last.traits, link: last.link)]
    }

    private static func split(_ run: LeoMarkdownRun) -> [LeoMarkdownRun] {
        let text = run.text
        guard let detector = LeoChatText.linkDetector else { return [run] }
        var pieces: [LeoMarkdownRun] = []
        var cursor = text.startIndex
        for match in detector.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, LeoChatText.isAllowed(url),
                  let range = Range(match.range, in: text), range.lowerBound >= cursor else { continue }
            if range.lowerBound > cursor {
                pieces.append(LeoMarkdownRun(text: String(text[cursor..<range.lowerBound]), traits: run.traits))
            }
            pieces.append(LeoMarkdownRun(text: String(text[range]), traits: run.traits, link: url))
            cursor = range.upperBound
        }
        guard !pieces.isEmpty else { return [run] }
        if cursor < text.endIndex {
            pieces.append(LeoMarkdownRun(text: String(text[cursor...]), traits: run.traits))
        }
        return pieces
    }
}
