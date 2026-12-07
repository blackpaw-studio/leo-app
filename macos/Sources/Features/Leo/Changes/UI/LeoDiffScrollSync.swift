import AppKit
import LeoKit

/// Keeps a diff's sides level: scrolling any one moves the others so a line
/// they both show sits at the same height on each. TextKit estimates the
/// heights of text it hasn't laid out, and the sides' estimates differ, so
/// after a long jump the same origin needn't show the same line. Each follow
/// lays the other side out at its last offset, then corrects it from a line
/// on screen, a few rounds. A follower held at a document end can't move far
/// enough, so the side that moved meets it instead (and the rest follow it
/// there). Two sides for a side-by-side diff, three for the merge view.
@MainActor
final class LeoDiffScrollSync {
    /// A line on screen on side `source` (among `visible`) that side `target`
    /// shows on the same row, and that side's line beside it.
    typealias ReferencePair = @MainActor (_ source: Int, _ target: Int, _ visible: ClosedRange<Int>) -> (source: Int, target: Int)?

    private let sides: [LeoDiffSide]
    private let referencePair: ReferencePair
    private let didScroll: @MainActor () -> Void
    private var observers: [NSObjectProtocol] = []
    private var isLeveling = false
    private var isLevelScheduled = false
    /// The side scrolled last; the others follow it.
    private var leader: Int
    /// Each side's origin minus the first side's when they were last level:
    /// the next follow's first guess.
    private var offsets: [CGFloat]
    /// Level passes run, since the sync was made (tests).
    private(set) var levelPasses = 0

    init(sides: [LeoDiffSide], referencePair: @escaping ReferencePair, didScroll: @escaping @MainActor () -> Void) {
        self.sides = sides
        self.referencePair = referencePair
        self.didScroll = didScroll
        leader = sides.count - 1
        offsets = Array(repeating: 0, count: sides.count)
        for (index, side) in sides.enumerated() {
            let clip = side.scrollView.contentView
            clip.postsBoundsChangedNotifications = true
            observers.append(NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.isLeveling else { return }
                    self.leader = index
                    self.level()
                    self.didScroll()
                }
            })
        }
    }

    /// A side-by-side diff's two sides, paired by `layout`.
    convenience init(
        old: LeoDiffSide, new: LeoDiffSide, layout: @escaping @MainActor () -> LeoSideBySideLayout?,
        didScroll: @escaping @MainActor () -> Void
    ) {
        self.init(sides: [old, new], referencePair: { source, _, visible in
            guard let layout = layout() else { return nil }
            return Self.referencePair(in: layout, from: source == 0 ? .old : .new, visible: visible)
        }, didScroll: didScroll)
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Levels the other sides against the one scrolled last.
    func level() {
        guard !isLeveling else { return }
        isLeveling = true
        defer { isLeveling = false }
        levelPasses += 1
        follow(leader)
    }

    /// `side` moved by itself (a jump): levels the others against it.
    func level(from side: LeoDiffSide) {
        guard let index = sides.firstIndex(where: { $0 === side }) else { return }
        leader = index
        level()
    }

    /// Levels again once the current layout pass is over: a pass that laid
    /// out more text may have corrected TextKit's estimates on one side.
    func scheduleLevel() {
        guard !isLevelScheduled else { return }
        isLevelScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isLevelScheduled = false
            level()
            didScroll()
        }
    }

    private func follow(_ source: Int) {
        // A scroll posts before TextKit lays out what came into view.
        sides[source].layOutViewport()
        let targets = sides.indices.filter { $0 != source }
        // A side held at a document end moved the source: the others follow it again.
        if let holder = targets.first(where: { align($0, to: source) }) {
            for target in targets where target != holder { _ = align(target, to: source) }
        }
        let first = sides[0].scrollView.contentView.bounds.minY
        offsets = sides.map { $0.scrollView.contentView.bounds.minY - first }
    }

    /// Moves `target` level with `source`; true when `target` was held at a
    /// document end and `source` moved to meet it.
    private func align(_ targetIndex: Int, to sourceIndex: Int) -> Bool {
        let source = sides[sourceIndex]
        let target = sides[targetIndex]
        let origin = source.scrollView.contentView.bounds.origin
        target.scroll(to: NSPoint(x: origin.x, y: origin.y - offsets[sourceIndex] + offsets[targetIndex]))
        guard let visible = source.viewportLines, let pair = referencePair(sourceIndex, targetIndex, visible),
              let sourceTop = source.offsetFromTop(ofLine: pair.source) else { return false }
        for _ in 0..<LeoEditorViewStack.maxAnchorRounds {
            guard let targetTop = target.offsetFromTop(ofLine: pair.target) else { break }
            let miss = targetTop - sourceTop
            if abs(miss) <= LeoEditorViewStack.anchorTolerance { break }
            let clip = target.scrollView.contentView
            let before = clip.bounds.minY
            target.scroll(to: NSPoint(x: origin.x, y: before + miss))
            if clip.bounds.minY == before { break }
        }
        // Held at a document end: the side that moved meets it.
        guard let targetTop = target.offsetFromTop(ofLine: pair.target),
              abs(targetTop - sourceTop) > LeoEditorViewStack.anchorTolerance else { return false }
        let clip = source.scrollView.contentView
        source.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.bounds.minY - (targetTop - sourceTop)))
        return true
    }

    /// A line on screen on `side` that the other side shows too, and the
    /// other side's line beside it, skipping lines either side hides.
    private static func referencePair(
        in layout: LeoSideBySideLayout, from side: LeoSideBySideLayout.Side, visible lines: ClosedRange<Int>
    ) -> (source: Int, target: Int)? {
        let pairs = layout.pairs
        let key: (LeoSideBySideLayout.Pair) -> Int = side == .old ? { $0.old } : { $0.new }
        var index = firstIndex(in: pairs, key: key, atLeast: lines.lowerBound)
        while index < pairs.count, key(pairs[index]) <= lines.upperBound {
            let pair = pairs[index]
            if case .hidden(let hidden) = layout.old.role(ofLine: pair.old) {
                index = firstIndex(in: pairs, key: { $0.old }, atLeast: hidden.lines.upperBound)
                continue
            }
            if case .hidden(let hidden) = layout.new.role(ofLine: pair.new) {
                index = firstIndex(in: pairs, key: { $0.new }, atLeast: hidden.lines.upperBound)
                continue
            }
            return side == .old ? (pair.old, pair.new) : (pair.new, pair.old)
        }
        return nil
    }

    /// The first pair whose line (by `key`; ascending on both sides) is at least `line`.
    private static func firstIndex(
        in pairs: [LeoSideBySideLayout.Pair], key: (LeoSideBySideLayout.Pair) -> Int, atLeast line: Int
    ) -> Int {
        var low = 0
        var high = pairs.count
        while low < high {
            let mid = (low + high) / 2
            if key(pairs[mid]) < line { low = mid + 1 } else { high = mid }
        }
        return low
    }
}
