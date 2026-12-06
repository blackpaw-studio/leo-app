import AppKit
import LeoKit
import LeoSyntax

/// The declaration a hunk header names, from the grammar. git's funcname
/// heuristic takes the last line above the hunk that starts with a letter,
/// which in Swift is often the wrong declaration (an enum above the class
/// the change is in).
@MainActor
enum LeoDiffSymbols {
    /// Each hunk's innermost enclosing declaration at its first added line
    /// (its first removed line for a pure deletion): "" when the grammar
    /// finds none there, nil when that side has no grammar (or is too big
    /// to parse), so the header keeps git's symbol.
    static func symbols(for hunks: [LeoHunk], old: LeoEditorBuffer, new: LeoEditorBuffer) async -> [String?] {
        await new.highlighting.settled()
        await old.highlighting.settled()
        let newOutline = await outline(of: new)
        let oldOutline = await outline(of: old)
        return hunks.map { hunk in
            if let line = hunk.lines.first(where: { $0.kind == .added })?.newNumber {
                return symbol(in: newOutline, of: new, atLine: line - 1)
            }
            if let line = hunk.lines.first(where: { $0.kind == .removed })?.oldNumber {
                return symbol(in: oldOutline, of: old, atLine: line - 1)
            }
            return nil
        }
    }

    /// The buffer's declarations; nil without a grammar, past the parse
    /// limit, or when an edit overtook the parse.
    private static func outline(of buffer: LeoEditorBuffer) async -> LeoTreeSitterDocument.Outline? {
        guard buffer.highlighting.engine == .treeSitter,
              buffer.textStorage.length <= LeoEditorHighlighting.symbolsLimit else { return nil }
        return await buffer.highlighting.outline()
    }

    private static func symbol(in outline: LeoTreeSitterDocument.Outline?, of buffer: LeoEditorBuffer, atLine line: Int) -> String? {
        guard let outline, let offset = buffer.lineIndex.range(ofLine: line)?.lowerBound else { return nil }
        return outline.enclosing(at: offset).last?.name ?? ""
    }
}
