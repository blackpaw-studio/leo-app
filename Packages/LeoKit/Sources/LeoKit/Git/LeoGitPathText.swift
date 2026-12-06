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

    /// Header lines of a patch name the files it touches. Hunk lines start with a space, `+`,
    /// `-` or `\`, so a `diff --git` / `rename` / `copy` line can only be a header; `---`/`+++`
    /// lines are checked too (a hunk body line that happens to read `--- …` and holds U+FFFD is
    /// refused as well, which is the safe side).
    static func requireAddressable(patch: Data) throws(LeoGitError) {
        let prefixes = ["diff --git ", "--- ", "+++ ", "rename from ", "rename to ", "copy from ", "copy to "].map { Array($0.utf8) }
        let marker: [UInt8] = [0xEF, 0xBF, 0xBD]
        for line in patch.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
            guard prefixes.contains(where: { line.starts(with: $0) }) else { continue }
            if line.indices.dropLast(2).contains(where: { Array(line[$0..<$0 + 3]) == marker }) {
                throw .unaddressablePath(decode(line).text)
            }
        }
    }
}
