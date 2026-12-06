import AppKit
import LeoKit

/// Keeps a diff's two sides level: scrolling either moves the other so a line
/// both sides show sits at the same height on each. TextKit estimates the
/// heights of text it hasn't laid out, and the two sides' estimates differ,
/// so after a long jump the same origin needn't show the same line. Each
/// follow lays the other side out at its last offset, then corrects it from a
/// line on screen, a few rounds. A follower held at a document end can't move
/// far enough, so the side that moved meets it instead.
@MainActor
final class LeoDiffScrollSync {
    private let old: LeoDiffSide
    private let new: LeoDiffSide
    private let layout: @MainActor () -> LeoSideBySideLayout?
    private let didScroll: @MainActor () -> Void
    private var observers: [NSObjectProtocol] = []
    private var isLeveling = false
    private var isLevelScheduled = false
    /// The side scrolled last; the other follows it.
    private var leader: LeoSideBySideLayout.Side = .new
    /// The old side's origin minus the new side's when they were last level:
    /// the next follow's first guess.
    private var offset: CGFloat = 0
    /// Level passes run, since the sync was made (tests).
    private(set) var levelPasses = 0

    init(
        old: LeoDiffSide, new: LeoDiffSide, layout: @escaping @MainActor () -> LeoSideBySideLayout?,
        didScroll: @escaping @MainActor () -> Void
    ) {
        self.old = old
        self.new = new
        self.layout = layout
        self.didScroll = didScroll
        for side in [old, new] {
            let clip = side.scrollView.contentView
            clip.postsBoundsChangedNotifications = true
            let which = side.side
            observers.append(NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.isLeveling else { return }
                    self.leader = which
                    self.level()
                    self.didScroll()
                }
            })
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Levels the other side against the one scrolled last.
    func level() {
        guard !isLeveling else { return }
        isLeveling = true
        defer { isLeveling = false }
        levelPasses += 1
        let (source, target) = leader == .old ? (old, new) : (new, old)
        follow(source, with: target)
    }

    /// `side` moved by itself (a jump): levels the other against it.
    func level(from side: LeoSideBySideLayout.Side) {
        leader = side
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

    private func follow(_ source: LeoDiffSide, with target: LeoDiffSide) {
        // A scroll posts before TextKit lays out what came into view.
        source.layOutViewport()
        let origin = source.scrollView.contentView.bounds.origin
        let guess = target.side == .old ? origin.y + offset : origin.y - offset
        target.scroll(to: NSPoint(x: origin.x, y: guess))
        if let (sourceLine, targetLine) = referencePair(on: source), let sourceTop = source.offsetFromTop(ofLine: sourceLine) {
            for _ in 0..<LeoEditorViewStack.maxAnchorRounds {
                guard let targetTop = target.offsetFromTop(ofLine: targetLine) else { break }
                let miss = targetTop - sourceTop
                if abs(miss) <= LeoEditorViewStack.anchorTolerance { break }
                let clip = target.scrollView.contentView
                let before = clip.bounds.minY
                target.scroll(to: NSPoint(x: origin.x, y: before + miss))
                if clip.bounds.minY == before { break }
            }
            // Held at a document end: the side that moved meets it.
            if let targetTop = target.offsetFromTop(ofLine: targetLine),
               abs(targetTop - sourceTop) > LeoEditorViewStack.anchorTolerance {
                let clip = source.scrollView.contentView
                source.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.bounds.minY - (targetTop - sourceTop)))
            }
        }
        let oldY = old.scrollView.contentView.bounds.minY
        let newY = new.scrollView.contentView.bounds.minY
        offset = oldY - newY
    }

    /// A line on screen on `source` that the other side shows too, and the
    /// other side's line beside it.
    private func referencePair(on source: LeoDiffSide) -> (Int, Int)? {
        guard let layout = layout(), let lines = source.viewportLines else { return nil }
        let pairs = layout.pairs
        let key: (LeoSideBySideLayout.Pair) -> Int = source.side == .old ? { $0.old } : { $0.new }
        var index = Self.firstIndex(in: pairs, key: key, atLeast: lines.lowerBound)
        while index < pairs.count, key(pairs[index]) <= lines.upperBound {
            let pair = pairs[index]
            if case .hidden(let hidden) = layout.old.role(ofLine: pair.old) {
                index = Self.firstIndex(in: pairs, key: { $0.old }, atLeast: hidden.lines.upperBound)
                continue
            }
            if case .hidden(let hidden) = layout.new.role(ofLine: pair.new) {
                index = Self.firstIndex(in: pairs, key: { $0.new }, atLeast: hidden.lines.upperBound)
                continue
            }
            return source.side == .old ? (pair.old, pair.new) : (pair.new, pair.old)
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
