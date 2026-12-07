import Foundation

/// One change bar: lines are 0-based indices into the new text.
public enum LeoLineChange: Equatable, Sendable {
    case added(lines: Range<Int>)
    case modified(lines: Range<Int>)
    /// Lines were removed after this line; -1 means before the first line.
    case deleted(afterLine: Int)
}

public enum LeoLineDiffResult: Equatable, Sendable {
    case changes([LeoLineChange])
    /// The texts differ by more than the edit-distance cap; draw no bars.
    case tooLarge
}

/// Myers line diff for change bars and a token diff for intra-line marks.
/// Lines keep their terminators, so a missing final newline or CRLF vs LF
/// counts as a change, as it does in `git diff`.
public enum LeoLineDiff {
    /// Plenty for hand edits and small generated changes; bounds the work
    /// and trace memory (about D^2 integers) on huge files.
    public static let defaultMaxEditDistance = 2000

    /// Diffs `old` against `new`. Checks for task cancellation every step,
    /// so a newer edit can cancel a diff over a large file.
    public static func changes(
        from old: String,
        to new: String,
        maxEditDistance: Int = defaultMaxEditDistance
    ) throws -> LeoLineDiffResult {
        let (oldIDs, newIDs) = identifiers(lines(of: old), lines(of: new))
        guard let hunks = try LeoMyersDiff.hunks(old: oldIDs, new: newIDs, maxEditDistance: maxEditDistance) else {
            return .tooLarge
        }
        return .changes(hunks.flatMap(change(for:)))
    }

    /// The raw differing runs between `old` and `new` (line indices on each side), or nil past the cap.
    /// `ignoringWhitespace` compares lines with all whitespace removed, like `git diff -w`.
    static func hunkRanges(
        from old: String,
        to new: String,
        maxEditDistance: Int = defaultMaxEditDistance,
        ignoringWhitespace: Bool = false
    ) throws -> [LeoDiffHunk]? {
        let key: (String) -> String = ignoringWhitespace ? { $0.filter { !$0.isWhitespace } } : { $0 }
        return try hunkRanges(fromLines: lines(of: old).map(key), toLines: lines(of: new).map(key), maxEditDistance: maxEditDistance)
    }

    /// `hunkRanges` over already-split lines, compared exactly; nil past the cap.
    static func hunkRanges(fromLines old: [String], toLines new: [String], maxEditDistance: Int) throws -> [LeoDiffHunk]? {
        let (oldIDs, newIDs) = identifiers(old, new)
        return try LeoMyersDiff.hunks(old: oldIDs, new: newIDs, maxEditDistance: maxEditDistance)
    }

    /// UTF-16 ranges that differ within a line, per side, from a word-level
    /// diff (runs of word characters, whitespace, or single symbols). With
    /// `maxChangedShare`, a pair where more than that share of either line's
    /// non-whitespace tokens changed gets no ranges: highlighting most of a
    /// rewritten line is noise.
    public static func tokenChanges(from old: String, to new: String, maxChangedShare: Double? = nil) -> (old: [Range<Int>], new: [Range<Int>]) {
        let oldTokens = tokens(of: old)
        let newTokens = tokens(of: new)
        let (oldIDs, newIDs) = identifiers(oldTokens.map(\.text), newTokens.map(\.text))
        // Unbounded cap: a line's token count is small and never cancelled.
        let hunks = (try? LeoMyersDiff.hunks(old: oldIDs, new: newIDs, maxEditDistance: Int.max)) ?? nil
        guard let hunks else { return ([], []) }
        if let maxChangedShare,
           changedShare(oldTokens, hunks.map(\.oldRange)) > maxChangedShare
            || changedShare(newTokens, hunks.map(\.newRange)) > maxChangedShare {
            return ([], [])
        }
        return (
            hunks.compactMap { span(oldTokens, $0.oldRange) },
            hunks.compactMap { span(newTokens, $0.newRange) }
        )
    }

    // MARK: Lines

    static func lines(of text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            // "\r\n" is one Character in Swift, so a CRLF line ends here too.
            if character == "\n" || character == "\r\n" {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func identifiers(_ old: [String], _ new: [String]) -> ([Int], [Int]) {
        var ids: [String: Int] = [:]
        func id(_ value: String) -> Int {
            if let existing = ids[value] { return existing }
            ids[value] = ids.count
            return ids.count - 1
        }
        return (old.map(id), new.map(id))
    }

    private static func change(for hunk: LeoDiffHunk) -> [LeoLineChange] {
        let removed = hunk.oldRange.count
        let inserted = hunk.newRange.count
        let start = hunk.newRange.lowerBound
        let paired = min(removed, inserted)
        var result: [LeoLineChange] = []
        if paired > 0 { result.append(.modified(lines: start..<(start + paired))) }
        if inserted > paired { result.append(.added(lines: (start + paired)..<(start + inserted))) }
        if removed > paired { result.append(.deleted(afterLine: start + paired - 1)) }
        return result
    }

    // MARK: Tokens

    private struct Token {
        let text: String
        let range: Range<Int>
    }

    private static func tokens(of line: String) -> [Token] {
        var result: [Token] = []
        var offset = 0
        var run = ""
        var runStart = 0
        var runKind = Kind.symbol
        func flush() {
            guard !run.isEmpty else { return }
            result.append(Token(text: run, range: runStart..<offset))
            run = ""
        }
        for character in line {
            let kind = Kind(character)
            if kind == .symbol || kind != runKind { flush() }
            if run.isEmpty {
                runStart = offset
                runKind = kind
            }
            run.append(character)
            offset += character.utf16.count
            if kind == .symbol { flush() }
        }
        flush()
        return result
    }

    private enum Kind {
        case word, space, symbol
        init(_ character: Character) {
            if character.isWhitespace {
                self = .space
            } else if character.isLetter || character.isNumber || character == "_" {
                self = .word
            } else {
                self = .symbol
            }
        }
    }

    /// The share of `tokens` that aren't whitespace and fall in `changed`.
    private static func changedShare(_ tokens: [Token], _ changed: [Range<Int>]) -> Double {
        let isWord = tokens.map { !$0.text.allSatisfy(\.isWhitespace) }
        let total = isWord.filter { $0 }.count
        guard total > 0 else { return 0 }
        let hit = changed.reduce(0) { sum, range in sum + range.filter { isWord[$0] }.count }
        return Double(hit) / Double(total)
    }

    private static func span(_ tokens: [Token], _ range: Range<Int>) -> Range<Int>? {
        guard let first = tokens[safe: range.lowerBound], let last = tokens[safe: range.upperBound - 1] else { return nil }
        return first.range.lowerBound..<last.range.upperBound
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// A run of differing items: `oldRange` in the old sequence became `newRange`.
struct LeoDiffHunk: Equatable {
    let oldRange: Range<Int>
    let newRange: Range<Int>
}

/// Myers' O(ND) shortest edit script over integer-coded items, with the
/// common prefix and suffix trimmed first.
enum LeoMyersDiff {
    /// The differing hunks in ascending order, or nil when the edit distance
    /// exceeds `maxEditDistance`. Throws `CancellationError` if the task is cancelled.
    static func hunks(old: [Int], new: [Int], maxEditDistance: Int) throws -> [LeoDiffHunk]? {
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        let a = Array(old[prefix..<(old.count - suffix)])
        let b = Array(new[prefix..<(new.count - suffix)])

        guard let matches = try diagonals(a, b, maxEditDistance: maxEditDistance) else { return nil }

        // Hunks are the gaps between consecutive matched runs.
        var hunks: [LeoDiffHunk] = []
        var oldPos = 0
        var newPos = 0
        func close(untilOld oldEnd: Int, new newEnd: Int) {
            guard oldEnd > oldPos || newEnd > newPos else { return }
            hunks.append(LeoDiffHunk(
                oldRange: (prefix + oldPos)..<(prefix + oldEnd),
                newRange: (prefix + newPos)..<(prefix + newEnd)))
        }
        for match in matches {
            close(untilOld: match.x, new: match.y)
            oldPos = match.x + match.length
            newPos = match.y + match.length
        }
        close(untilOld: a.count, new: b.count)
        return hunks
    }

    private struct Match { let x: Int; let y: Int; let length: Int }

    /// Matched diagonal runs of the shortest edit path, ascending.
    private static func diagonals(_ a: [Int], _ b: [Int], maxEditDistance: Int) throws -> [Match]? {
        let n = a.count
        let m = b.count
        if n == 0 && m == 0 { return [] }
        let limit = min(n + m, maxEditDistance)
        let offset = limit + 1
        var v = [Int](repeating: 0, count: 2 * limit + 3)
        // trace[d][k + d] is v[k] after round d, for k in -d...d.
        var trace: [[Int]] = []
        var finalD: Int?

        search: for d in 0...limit {
            try Task.checkCancellation()
            for k in stride(from: -d, through: d, by: 2) {
                var x = (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1]))
                    ? v[offset + k + 1] : v[offset + k - 1] + 1
                var y = x - k
                while x < n, y < m, a[x] == b[y] { x += 1; y += 1 }
                v[offset + k] = x
                if x >= n && y >= m {
                    trace.append(Array(v[(offset - d)...(offset + d)]))
                    finalD = d
                    break search
                }
            }
            trace.append(Array(v[(offset - d)...(offset + d)]))
        }
        guard let finalD else { return nil }

        var matches: [Match] = []
        var x = n
        var y = m
        for d in stride(from: finalD, through: 1, by: -1) {
            let k = x - y
            let previous = trace[d - 1]
            let prevK = previousDiagonal(k: k, d: d, previous: previous)
            let prevX = previous[prevK + d - 1]
            // An insertion (move down from k+1) keeps x; a deletion (move
            // right from k-1) advances it. The rest of the way is a matched run.
            let afterEditX = prevK == k + 1 ? prevX : prevX + 1
            let run = x - afterEditX
            if run > 0 { matches.append(Match(x: afterEditX, y: afterEditX - k, length: run)) }
            x = prevX
            y = prevX - prevK
        }
        if x > 0 { matches.append(Match(x: 0, y: 0, length: x)) }
        return matches.reversed()
    }

    /// The diagonal round d's path on diagonal `k` came from, given round d-1's endpoints.
    private static func previousDiagonal(k: Int, d: Int, previous: [Int]) -> Int {
        func value(_ kk: Int) -> Int { previous[kk + d - 1] }
        return (k == -d || (k != d && value(k - 1) < value(k + 1))) ? k + 1 : k - 1
    }
}
