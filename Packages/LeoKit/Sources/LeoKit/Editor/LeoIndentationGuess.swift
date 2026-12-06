import Foundation

public enum LeoIndentation: Equatable, Sendable {
    case spaces(Int)
    case tabs

    public var label: String {
        switch self {
        case .spaces(let width): "Spaces: \(width)"
        case .tabs: "Tabs"
        }
    }
}

/// Guesses how a file indents from its first lines, for the status bar.
public enum LeoIndentationGuess {
    public static let linesRead = 1000
    private static let stepWidths: Set<Int> = [2, 3, 4, 8]

    /// Tabs when more indented lines start with a tab than with spaces; otherwise the most
    /// common step in leading-space width from one indented line to the next (2, 3, 4 or 8),
    /// so a stray alignment line doesn't outvote the real step. `fallback` when nothing is indented.
    public static func guess(_ text: String, fallback: LeoIndentation = .spaces(4)) -> LeoIndentation {
        var tabLines = 0, spaceLines = 0
        var steps: [Int: Int] = [:]
        var previousWidth = 0
        // Split the UTF-8 bytes: as Characters, "\r\n" is one grapheme and never equals "\n".
        for rawLine in text.utf8.split(separator: 0x0A, maxSplits: linesRead, omittingEmptySubsequences: false).prefix(linesRead) {
            let line = rawLine.last == 0x0D ? rawLine.dropLast() : rawLine
            guard let first = line.first, first == 0x09 || first == 0x20 else {
                if !line.isEmpty { previousWidth = 0 }
                continue
            }
            if first == 0x09 { tabLines += 1; continue }
            let width = line.prefix { $0 == 0x20 }.count
            // A line of only spaces says nothing.
            guard width < line.count else { continue }
            spaceLines += 1
            let step = abs(width - previousWidth)
            if stepWidths.contains(step) { steps[step, default: 0] += 1 }
            previousWidth = width
        }
        if tabLines > spaceLines { return .tabs }
        guard let best = steps.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }) else {
            return tabLines == 0 && spaceLines == 0 ? fallback : (spaceLines > 0 ? .spaces(4) : .tabs)
        }
        return .spaces(best.key)
    }
}
