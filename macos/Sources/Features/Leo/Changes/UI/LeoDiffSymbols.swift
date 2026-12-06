import AppKit
import LeoKit
import LeoSyntax

/// The declaration a hunk header names, from the grammar. git's funcname
/// heuristic takes the last line above the hunk that starts with a letter,
/// which in Swift is often the wrong declaration (an enum above the class
/// the change is in).
@MainActor
enum LeoDiffSymbols {
    /// Line prefixes of doc comments and attributes, which belong to the
    /// declaration below them.
    static let decorationPrefixes = ["//", "/*", "*", "@", "#["]
    /// How far below a doc comment or attribute its declaration is looked for.
    static let maxDecorationLines = 50

    /// Each hunk's innermost enclosing declaration at its first added line
    /// (its first removed line for a pure deletion), or, when that line is a
    /// doc comment or attribute, the declaration it belongs to: "" when the
    /// grammar finds none there, nil when that side has no grammar (or is too
    /// big to parse), so the header keeps git's symbol.
    /// Nil entries make the header fall back to git's symbol, and an edit that
    /// overtook the parse drops the whole result (it describes text no longer shown).
    /// `parsed` runs once both parses have landed, before the result is checked (tests).
    static func symbols(
        for hunks: [LeoHunk], old: LeoEditorBuffer, new: LeoEditorBuffer, parsed: @MainActor () -> Void = {}
    ) async -> [String?]? {
        let (oldText, newText) = (old.textStorage.string, new.textStorage.string)
        await new.highlighting.settled()
        await old.highlighting.settled()
        let newSide = await outline(of: new).map { Side(buffer: new, outline: $0) }
        let oldSide = await outline(of: old).map { Side(buffer: old, outline: $0) }
        parsed()
        // A grammar-coloured side with no outline was overtaken by an edit, even one since undone.
        guard newSide != nil || !expectsOutline(of: new), oldSide != nil || !expectsOutline(of: old) else { return nil }
        guard old.textStorage.string == oldText, new.textStorage.string == newText else { return nil }
        return hunks.map { hunk in
            if let line = hunk.lines.first(where: { $0.kind == .added })?.newNumber {
                return newSide.map { $0.symbol(atLine: line - 1) } ?? nil
            }
            if let line = hunk.lines.first(where: { $0.kind == .removed })?.oldNumber {
                return oldSide.map { $0.symbol(atLine: line - 1) } ?? nil
            }
            return nil
        }
    }

    /// How many times a result overtaken by an edit is asked for again before the headers keep git's symbol.
    static let maxAttempts = 3

    /// `symbols`, asked again when an edit overtook it, up to `maxAttempts`; nil when the text never held still.
    static func symbolsSettled(
        for hunks: [LeoHunk], old: LeoEditorBuffer, new: LeoEditorBuffer, parsed: @MainActor () -> Void = {}
    ) async -> [String?]? {
        for _ in 0..<maxAttempts {
            if Task.isCancelled { return nil }
            if let result = await symbols(for: hunks, old: old, new: new, parsed: parsed) { return result }
        }
        return nil
    }

    private static func expectsOutline(of buffer: LeoEditorBuffer) -> Bool {
        buffer.highlighting.engine == .treeSitter && buffer.textStorage.length <= LeoEditorHighlighting.symbolsLimit
    }

    /// The buffer's declarations; nil without a grammar, past the parse
    /// limit, or when an edit overtook the parse.
    private static func outline(of buffer: LeoEditorBuffer) async -> LeoTreeSitterDocument.Outline? {
        guard buffer.highlighting.engine == .treeSitter,
              buffer.textStorage.length <= LeoEditorHighlighting.symbolsLimit else { return nil }
        return await buffer.highlighting.outline()
    }

    static let maxSignatureLength = 200

    /// A declaration's first line as a header shows it: one line, spaces collapsed, no opening brace.
    static func signature(ofLine line: String) -> String {
        // A minified or generated line can be megabytes: only what a header can show is worked on.
        let collapsed = line.prefix(maxSignatureLength * 4).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: "( ", with: "(").replacingOccurrences(of: " )", with: ")")
        let trimmed = collapsed.hasSuffix("{") ? String(collapsed.dropLast()).trimmingCharacters(in: .whitespaces) : collapsed
        return String(trimmed.prefix(maxSignatureLength))
    }

    /// A line that is only a comment or attribute ("@discardableResult", "@available(macOS 14, *)", "/// Closes."),
    /// not a declaration that starts with one ("@MainActor final class Tabs {"). Rust's `#[derive(..)]` too.
    static func isDecorationOnly(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if ["//", "/*", "*"].contains(where: trimmed.hasPrefix) { return true }
        return trimmed.range(of: #"^(@|#\[)[A-Za-z_][\w.:]*(\(.*\))?\]?$"#, options: .regularExpression) != nil
    }

    static func isDecoration(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return decorationPrefixes.contains { trimmed.hasPrefix($0) }
    }

    /// One side's text and declarations.
    @MainActor
    private struct Side {
        let buffer: LeoEditorBuffer
        let outline: LeoTreeSitterDocument.Outline
        /// The declaration starting on each line (the outermost, when several do).
        let starts: [Int: LeoTreeSitterDocument.Symbol]

        init(buffer: LeoEditorBuffer, outline: LeoTreeSitterDocument.Outline) {
            self.buffer = buffer
            self.outline = outline
            starts = Dictionary(outline.symbols.map { ($0.line, $0) }, uniquingKeysWith: { first, _ in first })
        }

        func symbol(atLine line: Int) -> String? {
            guard let offset = buffer.lineIndex.range(ofLine: line)?.lowerBound else { return nil }
            let found = declaration(decoratedFrom: line) ?? outline.enclosing(at: offset).last
            return found.map(signature(of:)) ?? ""
        }

        /// The declaration's own first line, as a header shows it; its name when that line can't be read.
        private func signature(of symbol: LeoTreeSitterDocument.Symbol) -> String {
            let string = buffer.textStorage.string as NSString
            // The symbol starts at its attributes, which sit on lines of their own: the declaration is the first line past them.
            for line in symbol.line..<(symbol.line + LeoDiffSymbols.maxDecorationLines) {
                guard let range = buffer.lineIndex.range(ofLine: line) else { break }
                let text = string.substring(with: NSRange(location: range.lowerBound, length: range.count))
                if LeoDiffSymbols.isDecorationOnly(text) { continue }
                let signature = LeoDiffSymbols.signature(ofLine: text)
                return signature.isEmpty ? symbol.name : signature
            }
            return symbol.name
        }

        /// When `line` is a doc comment or attribute, the declaration it
        /// belongs to: the first one starting on it or below it, past more
        /// doc comments and attributes.
        private func declaration(decoratedFrom line: Int) -> LeoTreeSitterDocument.Symbol? {
            guard isDecoration(atLine: line) else { return nil }
            for current in line..<(line + LeoDiffSymbols.maxDecorationLines) {
                if let symbol = starts[current] { return symbol }
                guard isDecoration(atLine: current) else { return nil }
            }
            return nil
        }

        private func isDecoration(atLine line: Int) -> Bool {
            guard let range = buffer.lineIndex.range(ofLine: line) else { return false }
            let text = buffer.textStorage.string as NSString
            return LeoDiffSymbols.isDecoration(text.substring(with: NSRange(location: range.lowerBound, length: range.count)))
        }
    }
}
