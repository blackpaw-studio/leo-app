import Foundation

extension LeoMultiSelection {
    /// ⌥-click: adds a caret at `location`, or removes the one already there.
    /// The last caret is never removed.
    public func togglingCaret(at location: Int) -> LeoMultiSelection {
        let hit = carets.firstIndex { $0.lower <= location && location <= $0.upper }
        guard let hit else {
            let added = LeoCaret(location)
            return LeoMultiSelection(carets + [added], primary: added)
        }
        guard carets.count > 1 else { return self }
        var rest = carets
        rest.remove(at: hit)
        return LeoMultiSelection(rest, primary: hit == primaryIndex ? rest[rest.count - 1] : primary)
    }

    /// ⌘D, as VS Code does it. With an empty primary, selects the word under
    /// it and the sequence then matches whole words only. With a selection the
    /// user made, it matches the text as a substring. Both are case-sensitive.
    /// Adds the next occurrence after the primary, wrapping and skipping ones
    /// already selected. The new one becomes primary.
    public func addingNextOccurrence(in text: NSString) -> LeoMultiSelection {
        let current = primary
        if current.isEmpty {
            guard let word = LeoWordCharacters.range(at: current.head, in: text) else { return self }
            var rest = carets
            rest[primaryIndex] = LeoCaret(anchor: word.location, head: NSMaxRange(word))
            return LeoMultiSelection(rest, primary: rest[primaryIndex], matchesWholeWords: true)
        }
        let needle = text.substring(with: current.range)
        let scopes = [
            NSRange(location: current.upper, length: text.length - current.upper),
            NSRange(location: 0, length: current.upper),
        ]
        for scope in scopes {
            var cursor = scope.location
            while cursor < NSMaxRange(scope) {
                let found = text.range(
                    of: needle, options: .literal,
                    range: NSRange(location: cursor, length: NSMaxRange(scope) - cursor)
                )
                guard found.location != NSNotFound else { break }
                if !matchesWholeWords || Self.isWholeWord(found, in: text), !isCovered(found) {
                    let added = LeoCaret(anchor: found.location, head: NSMaxRange(found))
                    return LeoMultiSelection(carets + [added], primary: added, matchesWholeWords: matchesWholeWords)
                }
                cursor = NSMaxRange(found)
            }
        }
        return self
    }

    /// Whether a selection already holds any of `range`. Adding it would only
    /// merge into that selection and the sequence would stop making progress.
    /// An empty caret doesn't cover: the new selection simply absorbs it.
    private func isCovered(_ range: NSRange) -> Bool {
        carets.contains { !$0.isEmpty && $0.lower < NSMaxRange(range) && range.location < $0.upper }
    }

    private static func isWholeWord(_ range: NSRange, in text: NSString) -> Bool {
        let before = range.location == 0 || !LeoWordCharacters.isWord(text.character(at: range.location - 1))
        let after = NSMaxRange(range) == text.length || !LeoWordCharacters.isWord(text.character(at: NSMaxRange(range)))
        return before && after
    }

    /// ⌥-drag: one caret per line from `start` to `end`, spanning their visual
    /// columns. A line shorter than a column gets that column clamped to its
    /// end. The primary is on the line the drag ended on.
    public static func column(
        from start: LeoColumnPoint, to end: LeoColumnPoint,
        in text: NSString, lines: LeoLineIndex, tabWidth: Int = 4
    ) -> LeoMultiSelection {
        let last = lines.lineCount - 1
        let first = max(0, min(min(start.line, end.line), last))
        let final = max(first, min(max(start.line, end.line), last))
        let carets: [LeoCaret] = (first...final).map { line in
            let content = lines.contentRange(ofLine: line, in: text) ?? NSRange(location: text.length, length: 0)
            let offset = { (column: Int) in
                LeoVisualColumns.offset(forColumn: max(column, 0), in: content, text: text, tabWidth: tabWidth)
            }
            return LeoCaret(anchor: offset(start.column), head: offset(end.column))
        }
        return LeoMultiSelection(carets, primary: carets[start.line <= end.line ? carets.count - 1 : 0])
    }
}
