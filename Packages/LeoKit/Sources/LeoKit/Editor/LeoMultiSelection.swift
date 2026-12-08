import Foundation

// Pure multi-cursor model for the editor (Foundation only, so it builds for
// iOS too). Offsets are UTF-16 code units, matching NSString and NSTextView.

/// One caret or selection. `anchor` stays put while `head` moves under ⇧-arrow.
public struct LeoCaret: Equatable, Hashable, Sendable {
    public var anchor: Int
    public var head: Int
    /// Where up and down aim, remembered across a run of vertical moves so a
    /// short line doesn't drag the caret left for good. The unit is the
    /// navigator's own (points for TextKit, visual columns for the logical
    /// navigator). Any non-vertical move or edit clears it.
    public var goalX: Double?

    public init(anchor: Int, head: Int, goalX: Double? = nil) {
        self.anchor = anchor
        self.head = head
        self.goalX = goalX
    }

    public init(_ location: Int) { self.init(anchor: location, head: location) }

    public var lower: Int { min(anchor, head) }
    public var upper: Int { max(anchor, head) }
    public var isEmpty: Bool { anchor == head }
    public var range: NSRange { NSRange(location: lower, length: upper - lower) }
}

/// Ordered, non-overlapping carets with one primary. The model, not AppKit,
/// is the source of truth: AppKit can hold and draw only one caret.
public struct LeoMultiSelection: Equatable, Sendable {
    public private(set) var carets: [LeoCaret]
    public private(set) var primaryIndex: Int
    /// Whether the current ⌘D sequence began from an empty caret, so it
    /// matches whole words only. Only `addingNextOccurrence` keeps it: every
    /// other change builds a new selection, which starts back at substrings.
    public private(set) var matchesWholeWords: Bool

    /// Sorts and merges `carets`. `primary` picks which merged caret is
    /// primary (the one containing it); by default the last one given.
    public init(_ carets: [LeoCaret], primary: LeoCaret? = nil) {
        self.init(carets, primary: primary, matchesWholeWords: false)
    }

    init(_ carets: [LeoCaret], primary: LeoCaret?, matchesWholeWords: Bool) {
        self.matchesWholeWords = matchesWholeWords
        let source = carets.isEmpty ? [LeoCaret(0)] : carets
        let wanted = primary ?? source[source.count - 1]
        let merged = Self.normalize(source)
        self.carets = merged
        self.primaryIndex = merged.firstIndex { $0.lower <= wanted.lower && wanted.upper <= $0.upper }
            ?? merged.firstIndex { $0.lower <= wanted.head && wanted.head <= $0.upper }
            ?? merged.count - 1
    }

    public init(caretAt location: Int) { self.init([LeoCaret(location)]) }

    public var primary: LeoCaret { carets[primaryIndex] }
    public var isMulti: Bool { carets.count > 1 }

    /// Only the primary caret, as Esc leaves it.
    public func collapsed() -> LeoMultiSelection { LeoMultiSelection([primary]) }

    /// Sorts and merges carets that overlap, or touch where one side is empty
    /// (a caret on the edge of a selection is absorbed by it).
    static func normalize(_ carets: [LeoCaret]) -> [LeoCaret] {
        let sorted = carets.sorted { ($0.lower, $0.upper) < ($1.lower, $1.upper) }
        return sorted.reduce(into: [LeoCaret]()) { out, next in
            guard let last = out.last else { out.append(next); return }
            let touches = last.upper == next.lower && (last.isEmpty || next.isEmpty)
            guard last.upper > next.lower || touches else { out.append(next); return }
            // The wider caret decides the direction and the remembered goal.
            let keep = (last.upper - last.lower >= next.upper - next.lower) ? last : next
            let lower = min(last.lower, next.lower), upper = max(last.upper, next.upper)
            out[out.count - 1] = keep.head >= keep.anchor
                ? LeoCaret(anchor: lower, head: upper, goalX: keep.goalX)
                : LeoCaret(anchor: upper, head: lower, goalX: keep.goalX)
        }
    }
}
