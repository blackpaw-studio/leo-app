import Foundation

/// What the Quick Open field means.
///
/// - `name:42` opens `name` at line 42.
/// - `:42` goes to line 42 of the current file.
/// - `@text` searches symbols in the current file.
/// - Anything else is a file query. A `:` that isn't followed only by a line
///   number (`tabs:`, `a:1:2`, `a:0`) stays part of the text.
public enum LeoQuickOpenQuery: Equatable, Sendable {
    case files(String, line: Int?)
    case line(Int)
    case symbols(String)

    /// A line number is at least 1.
    private static let maxLineDigits = 9

    public static func parse(_ input: String) -> LeoQuickOpenQuery {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("@") {
            return .symbols(text.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard let colon = text.lastIndex(of: ":"), let line = lineNumber(text[text.index(after: colon)...]) else {
            return .files(text, line: nil)
        }
        let name = text[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return text.first == ":" && text.count > 1 ? .line(line) : .files(text, line: nil) }
        return name.contains(":") ? .files(text, line: nil) : .files(name, line: line)
    }

    private static func lineNumber(_ digits: Substring) -> Int? {
        guard !digits.isEmpty, digits.count <= maxLineDigits, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
            let value = Int(digits), value >= 1
        else { return nil }
        return value
    }
}
