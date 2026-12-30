/// Back / Forward: what one window has shown, in order. A pure value; each
/// change returns a new history. `back` + `current` + `forward` are the
/// entries, oldest first.
struct LeoNavigationHistory: Equatable, Sendable {
    enum Direction: Sendable { case back, forward }
    /// The most entries kept.
    static let limit = 50

    let back: [LeoSidebarItemID]
    /// Nil once the current entry is pruned, so Back lands on `back.last`.
    let current: LeoSidebarItemID?
    let forward: [LeoSidebarItemID]

    init(back: [LeoSidebarItemID] = [], current: LeoSidebarItemID? = nil, forward: [LeoSidebarItemID] = []) {
        self.back = back
        self.current = current
        self.forward = forward
    }

    /// `item` is shown after the current entry, or in its place when the
    /// current one was only passed over. What was forward is gone.
    func visiting(_ item: LeoSidebarItemID, passingOverCurrent: Bool = false) -> Self {
        guard item != current else { return self }
        let kept = passingOverCurrent ? back : back + [current].compactMap { $0 }
        let before = kept.last == item ? kept.dropLast() : kept[...]
        return Self(back: Array(before.suffix(Self.limit - 1)), current: item)
    }

    /// Moves the position to the nearest `item` behind it; nothing is dropped.
    func goingBack(to item: LeoSidebarItemID) -> Self {
        guard let index = back.lastIndex(of: item) else { return self }
        let passed = Array(back[(index + 1)...]) + [current].compactMap { $0 }
        return Self(back: Array(back[..<index]), current: item, forward: passed + forward)
    }

    /// Moves the position to the nearest `item` ahead of it.
    func goingForward(to item: LeoSidebarItemID) -> Self {
        guard let index = forward.firstIndex(of: item) else { return self }
        let passed = [current].compactMap { $0 } + Array(forward[..<index])
        return Self(back: back + passed, current: item, forward: Array(forward[(index + 1)...]))
    }

    /// The closest entry in `direction` that `isWanted` accepts.
    func nearest(_ direction: Direction, where isWanted: (LeoSidebarItemID) -> Bool) -> LeoSidebarItemID? {
        switch direction {
        case .back: back.last(where: isWanted)
        case .forward: forward.first(where: isWanted)
        }
    }

    /// Without the entries `isGone` picks, and with the duplicate
    /// neighbours that leaves merged.
    func pruned(where isGone: (LeoSidebarItemID) -> Bool) -> Self {
        Self.merged(
            back: back.filter { !isGone($0) },
            current: current.flatMap { isGone($0) ? nil : $0 },
            forward: forward.filter { !isGone($0) })
    }

    /// `old`'s entries carry on as `new`'s.
    func replacing(_ old: LeoSidebarItemID, with new: LeoSidebarItemID) -> Self {
        let carried: (LeoSidebarItemID) -> LeoSidebarItemID = { $0 == old ? new : $0 }
        return Self.merged(back: back.map(carried), current: current.map(carried), forward: forward.map(carried))
    }

    private static func merged(back: [LeoSidebarItemID], current: LeoSidebarItemID?, forward: [LeoSidebarItemID]) -> Self {
        let behind = collapsed(back)
        let mergedBack = behind.last == current ? Array(behind.dropLast()) : behind
        // Forward's first neighbour is the current entry, else back's last.
        let neighbour = current ?? mergedBack.last
        let ahead = collapsed(forward)
        return Self(back: mergedBack, current: current, forward: ahead.first == neighbour ? Array(ahead.dropFirst()) : ahead)
    }

    private static func collapsed(_ items: [LeoSidebarItemID]) -> [LeoSidebarItemID] {
        items.enumerated().filter { $0.offset == 0 || items[$0.offset - 1] != $0.element }.map(\.element)
    }
}
