import Foundation

/// The search navigator's "files to include/exclude" fields.
public enum LeoSearchGlobs {
    /// Splits "macos/**, docs/**" into globs: commas separate, whitespace around each glob is
    /// trimmed, and empty entries are dropped. Commas inside `{…}` alternations or `[…]` classes,
    /// or escaped as `\,`, stay part of the glob, so `*.{ts,tsx}` is one glob.
    public static func parse(_ field: String) -> [String] {
        var globs: [String] = []
        var current = ""
        var braceDepth = 0
        var inBrackets = false
        var characters = field.makeIterator()
        while let character = characters.next() {
            switch character {
            case "\\":
                current.append(character)
                if let escaped = characters.next() { current.append(escaped) }
                continue
            case "," where braceDepth == 0 && !inBrackets:
                globs.append(current)
                current = ""
                continue
            case "[" where !inBrackets: inBrackets = true
            case "]" where inBrackets: inBrackets = false
            case "{" where !inBrackets: braceDepth += 1
            case "}" where !inBrackets && braceDepth > 0: braceDepth -= 1
            default: break
            }
            current.append(character)
        }
        globs.append(current)
        return globs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
