import LeoKit

/// What ↑ ↓ ← → and Return do to the dispatch popover while the sidebar has
/// the keyboard: → opens it for the selected grid agent, and the others act
/// on it only while the keyboard is what opened it.
enum LeoDispatchPopoverKeys {
    enum Key: CaseIterable, Sendable {
        case up, down, left, right, returnKey
    }

    enum Outcome: Equatable {
        /// The sidebar's own meaning stands.
        case passThrough
        /// Consumed, to no effect.
        case stay
        case open(LeoAgentRow.ID)
        case highlight(LeoDispatchRef)
        case activate(LeoDispatchRef)
        case close
    }

    /// - Parameters:
    ///   - openable: the selected grid agent, when it has dispatches.
    ///   - rows: the open popover's rows that can be opened, in order.
    static func outcome(
        for key: Key, openable: LeoAgentRow.ID?, isKeyboardOpen: Bool,
        highlight: LeoDispatchRef?, rows: [LeoDispatchRef]
    ) -> Outcome {
        guard isKeyboardOpen else {
            guard key == .right, let openable else { return .passThrough }
            return .open(openable)
        }
        let index = highlight.flatMap(rows.firstIndex)
        switch key {
        case .up: return step(to: index.map { $0 - 1 } ?? rows.count - 1, in: rows)
        case .down: return step(to: index.map { $0 + 1 } ?? 0, in: rows)
        case .left: return .close
        case .right: return .stay
        case .returnKey: return highlight.map(Outcome.activate) ?? .stay
        }
    }

    private static func step(to index: Int, in rows: [LeoDispatchRef]) -> Outcome {
        guard !rows.isEmpty else { return .stay }
        return .highlight(rows[min(max(index, 0), rows.count - 1)])
    }

    /// The highlight once the rows are `new`: it stays put, or, when its
    /// dispatch ended, goes to the next one still there, else the last.
    static func highlight(_ current: LeoDispatchRef?, from old: [LeoDispatchRef], to new: [LeoDispatchRef]) -> LeoDispatchRef? {
        guard let current, !new.contains(current) else { return current }
        let after = old.drop { $0 != current }.dropFirst()
        return after.first(where: new.contains) ?? new.last
    }
}
