import Foundation

public enum LeoCaretMovement: Equatable, Sendable {
    case left, right, up, down, wordLeft, wordRight, lineStart, lineEnd, documentStart, documentEnd

    var isVertical: Bool { self == .up || self == .down }
}

public enum LeoCaretDirection: Equatable, Sendable {
    case above, below
}

/// Where one caret goes. The app supplies a layout-aware implementation
/// (TextKit 2's `NSTextSelectionNavigation`, so wrap and word rules match
/// AppKit); `LeoLogicalCaretNavigator` is the layout-free one.
public protocol LeoCaretNavigator {
    /// The caret after `movement`. A vertical move reads the caret's `goalX`
    /// and returns it (set on the first move of a run). Other moves may leave
    /// it unset: the selection clears it.
    func destination(of caret: LeoCaret, _ movement: LeoCaretMovement, extending: Bool) -> LeoCaret

    /// An empty caret on the line above or below `caret`, aimed at its goal,
    /// or nil when there is no such line.
    func caretOnAdjacentLine(of caret: LeoCaret, _ direction: LeoCaretDirection) -> LeoCaret?
}

extension LeoMultiSelection {
    /// Moves every caret; ⇧ extends each from its own anchor. Carets that end
    /// up overlapping merge, and the primary follows its caret.
    public func moving(_ movement: LeoCaretMovement, extending: Bool, using navigator: any LeoCaretNavigator) -> LeoMultiSelection {
        let moved = carets.map { caret -> LeoCaret in
            var destination = navigator.destination(of: caret, movement, extending: extending)
            if !movement.isVertical { destination.goalX = nil }
            return destination
        }
        return LeoMultiSelection(moved, primary: moved[primaryIndex])
    }

    /// ⌃⇧↑/↓: a new caret on the line above the first caret, or below the
    /// last. Becomes primary. Unchanged at the first or last line.
    public func addingCaret(_ direction: LeoCaretDirection, using navigator: any LeoCaretNavigator) -> LeoMultiSelection {
        let source = direction == .above ? carets[0] : carets[carets.count - 1]
        guard let added = navigator.caretOnAdjacentLine(of: source, direction) else { return self }
        return LeoMultiSelection(carets + [added], primary: added)
    }
}

/// Moves by composed character and logical line, and keeps goal columns in
/// visual columns. Used where there is no layout (tests, off-screen work).
public struct LeoLogicalCaretNavigator: LeoCaretNavigator {
    private let text: NSString
    private let lines: LeoLineIndex
    private let tabWidth: Int

    public init(text: NSString, lines: LeoLineIndex, tabWidth: Int = 4) {
        self.text = text
        self.lines = lines
        self.tabWidth = tabWidth
    }

    public init(text: NSString, tabWidth: Int = 4) {
        self.init(text: text, lines: LeoLineIndex(text as String), tabWidth: tabWidth)
    }

    public func destination(of caret: LeoCaret, _ movement: LeoCaretMovement, extending: Bool) -> LeoCaret {
        if !extending, !caret.isEmpty {
            switch movement {
            case .left: return LeoCaret(caret.lower)
            case .right: return LeoCaret(caret.upper)
            default: break
            }
        }
        let (head, goal) = target(from: caret, movement)
        return extending
            ? LeoCaret(anchor: caret.anchor, head: head, goalX: goal)
            : LeoCaret(anchor: head, head: head, goalX: goal)
    }

    public func caretOnAdjacentLine(of caret: LeoCaret, _ direction: LeoCaretDirection) -> LeoCaret? {
        let line = lines.line(at: caret.head)
        let neighbour = direction == .above ? line - 1 : line + 1
        guard neighbour >= 0, neighbour < lines.lineCount else { return nil }
        let goal = goalColumn(of: caret, onLine: line)
        let head = offset(onLine: neighbour, column: goal)
        return LeoCaret(anchor: head, head: head, goalX: Double(goal))
    }

    private func target(from caret: LeoCaret, _ movement: LeoCaretMovement) -> (head: Int, goal: Double?) {
        let head = caret.head
        let line = lines.line(at: head)
        switch movement {
        case .left:
            return (head == 0 ? 0 : text.rangeOfComposedCharacterSequence(at: head - 1).location, nil)
        case .right:
            return (head >= text.length ? head : NSMaxRange(text.rangeOfComposedCharacterSequence(at: head)), nil)
        case .up, .down:
            let goal = goalColumn(of: caret, onLine: line)
            let neighbour = movement == .up ? line - 1 : line + 1
            guard neighbour >= 0, neighbour < lines.lineCount else {
                return (movement == .up ? 0 : text.length, Double(goal))
            }
            return (offset(onLine: neighbour, column: goal), Double(goal))
        case .lineStart:
            return (lines.range(ofLine: line)?.lowerBound ?? 0, nil)
        case .lineEnd:
            return (lines.contentRange(ofLine: line, in: text).map(NSMaxRange) ?? text.length, nil)
        case .documentStart:
            return (0, nil)
        case .documentEnd:
            return (text.length, nil)
        case .wordLeft:
            var index = head
            while index > 0, !LeoWordCharacters.isWord(text.character(at: index - 1)) { index -= 1 }
            while index > 0, LeoWordCharacters.isWord(text.character(at: index - 1)) { index -= 1 }
            return (index, nil)
        case .wordRight:
            var index = head
            while index < text.length, !LeoWordCharacters.isWord(text.character(at: index)) { index += 1 }
            while index < text.length, LeoWordCharacters.isWord(text.character(at: index)) { index += 1 }
            return (index, nil)
        }
    }

    private func goalColumn(of caret: LeoCaret, onLine line: Int) -> Int {
        if let goal = caret.goalX { return Int(goal) }
        let start = lines.range(ofLine: line)?.lowerBound ?? 0
        return LeoVisualColumns.column(of: caret.head, lineStart: start, in: text, tabWidth: tabWidth)
    }

    private func offset(onLine line: Int, column: Int) -> Int {
        guard let content = lines.contentRange(ofLine: line, in: text) else { return text.length }
        return LeoVisualColumns.offset(forColumn: column, in: content, text: text, tabWidth: tabWidth)
    }
}

/// What counts as part of a word for ⌘D and word movement.
enum LeoWordCharacters {
    static func isWord(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.alphanumerics.contains(scalar) || unit == 0x5F
    }

    static func range(at location: Int, in text: NSString) -> NSRange? {
        var lower = location, upper = location
        while lower > 0, isWord(text.character(at: lower - 1)) { lower -= 1 }
        while upper < text.length, isWord(text.character(at: upper)) { upper += 1 }
        return upper > lower ? NSRange(location: lower, length: upper - lower) : nil
    }
}
