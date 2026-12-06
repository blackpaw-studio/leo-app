import Foundation

/// Decoding of file names git hands back as raw bytes. A Linux remote can hold names that
/// aren't UTF-8; decoding them lossily makes `victim\xFF.txt` and a real `victim\u{FFFD}.txt`
/// the same `String`, so any operation keyed on the text could hit the wrong file. Lossy names
/// are flagged at decode time and every mutating operation refuses them.
enum LeoGitPathText {
    private static let replacement: Unicode.Scalar = "\u{FFFD}"

    /// The text of `bytes` and whether decoding had to replace invalid sequences.
    static func decode(_ bytes: some Sequence<UInt8>) -> (text: String, isLossy: Bool) {
        let array = Array(bytes)
        if let exact = String(bytes: array, encoding: .utf8) { return (exact, false) }
        return (String(decoding: array, as: UTF8.self), true)
    }

    /// False for any path containing U+FFFD: it may be a lossy decode, and even a genuine
    /// UTF-8 name with that character can't be told apart from one by its text alone.
    static func isAddressable(_ path: String) -> Bool {
        !path.unicodeScalars.contains(replacement)
    }

    static func requireAddressable(_ paths: [String]) throws(LeoGitError) {
        if let bad = paths.first(where: { !isAddressable($0) }) { throw .unaddressablePath(bad) }
    }

    /// Header lines of a patch name the files it touches, and git writes them C-quoted when the
    /// name has a control character, `"` or `\` (and, with `core.quotepath` on, any non-ASCII
    /// byte): `"v\357\277\275.txt"` is the file `v\u{FFFD}.txt`. Each header line is unquoted
    /// first, then refused when it isn't valid UTF-8 or holds U+FFFD. Hunk lines start with a
    /// space, `+`, `-` or `\`, so a `diff --git` / `rename` / `copy` line can only be a header;
    /// `---`/`+++` lines are checked too (a hunk body line that happens to read `--- …` is
    /// checked as well, which is the safe side). A quote that never closes or has an escape git
    /// doesn't write is refused rather than guessed at.
    static func requireAddressable(patch: Data) throws(LeoGitError) {
        let prefixes = ["diff --git ", "--- ", "+++ ", "rename from ", "rename to ", "copy from ", "copy to "].map { Array($0.utf8) }
        for line in patch.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
            guard prefixes.contains(where: { line.starts(with: $0) }) else { continue }
            guard let unquoted = unquotingTokens(Array(line)) else { throw .unaddressablePath(decode(line).text) }
            let text = decode(unquoted)
            if text.isLossy || !isAddressable(text.text) { throw .unaddressablePath(text.text) }
        }
    }

    /// `bytes` with every quoted token (one that starts the line or follows a space) replaced by
    /// what it decodes to; nil when a token is malformed.
    private static func unquotingTokens(_ bytes: [UInt8]) -> [UInt8]? {
        let quote = UInt8(ascii: "\""), space = UInt8(ascii: " ")
        var result: [UInt8] = []
        var index = 0
        while index < bytes.count {
            guard bytes[index] == quote, index == 0 || bytes[index - 1] == space else {
                result.append(bytes[index])
                index += 1
                continue
            }
            guard let token = LeoGitQuotedPath.scanQuoted(bytes, from: index) else { return nil }
            result += token.decoded
            index = token.end
        }
        return result
    }
}
