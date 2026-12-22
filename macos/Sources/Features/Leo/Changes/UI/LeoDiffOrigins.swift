import Foundation
import LeoKit

/// Each hunk header's chip: Committed · <sha> or Uncommitted (All changes), or
/// Staged / Unstaged / Partly staged (Uncommitted, once the index is known). Nothing
/// is worked out for a header until it first scrolls into view: in All
/// changes the hunk is classified from the merge-base, HEAD and working-tree
/// texts, and a committed one's sha comes from `git blame` over its HEAD
/// lines, at most `maxBlames` at a time (the status poll shares the host).
/// Blame answers go in a cache that outlives this object, so the headers a
/// re-diff rebuilds don't ask git again for the same HEAD lines.
@MainActor
final class LeoDiffOrigins {
    enum Chip: Equatable {
        case uncommitted
        /// The newest commit's abbreviated sha, once blame has answered.
        case committed(String?)
        /// Uncommitted scope: how much of the hunk is in the index.
        case staged, unstaged, partlyStaged

        var text: String {
            switch self {
            case .uncommitted: "Uncommitted"
            case .committed(let sha?): "Committed · \(sha)"
            case .committed(nil): "Committed"
            case .staged: "Staged"
            case .unstaged: "Unstaged"
            case .partlyStaged: "Partly staged"
            }
        }
    }

    /// How the scope decides a hunk's origin.
    enum Mode {
        /// All changes: three texts to compare.
        case classify(mergeBase: String, head: String, worktree: String)
        /// Uncommitted (or a fallback to it) with no index text: nothing is committed.
        case uncommitted
        /// Uncommitted with the index: each hunk's stage state from HEAD, the index and the worktree.
        case stage(head: String, index: String, worktree: String)
        /// One commit: every hunk is that commit's.
        case commit(String)
        /// HEAD couldn't be read: no chip.
        case unknown
    }

    typealias Blame = @Sendable (ClosedRange<Int>) async throws -> String?

    static let maxBlames = 2
    static let shortShaLength = 7

    private let mode: Mode
    private let hunks: [LeoHunk]
    private let blame: Blame
    private let blames: LeoDiffBlameCache
    /// The chips this object worked out itself: the only ones an action may rely on.
    private var resolved: [Int: Chip] = [:]
    /// Chips carried over from the header this one replaces: shown, never acted on.
    private var seeded: [Int: Chip] = [:]
    /// What each header shows: what is worked out, else what the previous header said.
    var chips: [Int: Chip] { seeded.merging(resolved) { _, own in own } }
    /// Hunks whose header has been in view (each is worked out once).
    private var seen: Set<Int> = []
    private var waiting: [(hunk: Int, lines: ClosedRange<Int>)] = []
    private var running = 0
    private var tasks: [Task<Void, Never>] = []
    private var isCancelled = false
    /// A chip changed.
    var onChange: (Int) -> Void = { _ in }

    init(mode: Mode, hunks: [LeoHunk], blames: LeoDiffBlameCache? = nil, blame: @escaping Blame) {
        self.mode = mode
        self.hunks = hunks
        let blames = blames ?? LeoDiffBlameCache()
        self.blames = blames
        self.blame = blame
        if case .classify(_, let head, _) = mode { blames.use(head: head) }
    }

    static func mode(for content: LeoDiffContent, newText: String) -> Mode {
        switch content.scope {
        case .commit(let sha): return .commit(sha)
        case .turn: return .unknown  // the whole diff is the turn's: no chip
        case .uncommitted:
            guard let index = content.indexText else { return .uncommitted }
            return .stage(head: content.oldText, index: index, worktree: newText)
        case .allChanges:
            guard let head = content.headText else { return .unknown }
            return .classify(mergeBase: content.oldText, head: head, worktree: newText)
        }
    }

    /// Chips to show until this object works its own out (a rebuilt header keeps what it said).
    func seed(chips: [Int: Chip]) { seeded = chips }

    /// The hunk's header came into view: its chip is worked out, once.
    func headerBecameVisible(_ hunk: Int) {
        guard !isCancelled, hunks.indices.contains(hunk), seen.insert(hunk).inserted else { return }
        switch mode {
        case .uncommitted: set(.uncommitted, for: hunk)
        case .commit(let sha): set(.committed(Self.short(sha)), for: hunk)
        case .unknown: break
        case .stage(let head, let index, let worktree):
            let target = hunks[hunk]
            track(Task { [weak self] in
                let state = await Task.detached(priority: .userInitiated) {
                    (try? LeoHunkClassifier.stageState(hunk: target, head: head, index: index, worktree: worktree)) ?? .partly
                }.value
                guard let self, !isCancelled else { return }
                set(Self.chip(for: state), for: hunk)
            })
        case .classify(let mergeBase, let head, let worktree):
            let target = hunks[hunk]
            track(Task { [weak self] in
                let found = await Task.detached(priority: .userInitiated) {
                    Self.classify(target, mergeBase: mergeBase, head: head, worktree: worktree)
                }.value
                self?.classified(hunk, found)
            })
        }
    }

    /// Waits for every classification and blame in flight (tests say what
    /// was asked without guessing how long to wait).
    func settle() async {
        while !tasks.isEmpty {
            let current = tasks
            tasks = []
            for task in current { await task.value }
        }
    }

    func cancel() {
        isCancelled = true
        tasks.forEach { $0.cancel() }
        waiting = []
    }

    // MARK: - Work

    private nonisolated static func classify(
        _ hunk: LeoHunk, mergeBase: String, head: String, worktree: String
    ) -> (origin: LeoHunkOrigin, headLines: ClosedRange<Int>?) {
        let origin = (try? LeoHunkClassifier.origin(hunk: hunk, mergeBase: mergeBase, head: head, worktree: worktree)) ?? .mixed
        guard origin == .committed else { return (origin, nil) }
        return (origin, (try? LeoHunkClassifier.headRange(of: hunk, head: head, worktree: worktree)) ?? nil)
    }

    private func classified(_ hunk: Int, _ found: (origin: LeoHunkOrigin, headLines: ClosedRange<Int>?)) {
        guard !isCancelled else { return }
        // A mixed hunk (committed, then edited again) shows as Uncommitted.
        guard found.origin == .committed else { return set(.uncommitted, for: hunk) }
        guard let lines = found.headLines else { return set(.committed(nil), for: hunk) }
        if let sha = blames[lines] { return set(.committed(Self.short(sha)), for: hunk) }
        set(.committed(nil), for: hunk)
        waiting.append((hunk, lines))
        startBlames()
    }

    private func startBlames() {
        while running < Self.maxBlames, !waiting.isEmpty, !isCancelled {
            let next = waiting.removeFirst()
            running += 1
            let blame = blame
            track(Task { [weak self] in
                let sha = try? await blame(next.lines)
                guard let self else { return }
                running -= 1
                if let sha { blames[next.lines] = sha }
                if let sha, !isCancelled { set(.committed(Self.short(sha)), for: next.hunk) }
                startBlames()
            })
        }
    }

    private static func chip(for state: LeoHunkStageState) -> Chip {
        switch state {
        case .staged: .staged
        case .unstaged: .unstaged
        case .partly: .partlyStaged
        }
    }

    /// The kind of a hunk with no chip yet.
    static func unknownKind(_ scope: LeoDiffScope) -> LeoHunkActionContext.Kind {
        switch scope {
        case .commit: .commit
        case .turn: .turn
        case .allChanges: .allChanges(nil)
        case .uncommitted: .uncommitted(nil)
        }
    }

    /// What hunk `hunk`'s actions depend on, as far as it is known yet.
    func actionKind(of hunk: Int, scope: LeoDiffScope) -> LeoHunkActionContext.Kind {
        let chip = resolved[hunk]
        switch scope {
        case .commit: return .commit
        case .turn: return .turn
        case .allChanges:
            switch chip {
            case .committed: return .allChanges(.committed)
            case .uncommitted: return .allChanges(.uncommitted)
            default: return .allChanges(nil)
            }
        case .uncommitted:
            switch chip {
            case .staged: return .uncommitted(.staged)
            case .unstaged: return .uncommitted(.unstaged)
            case .partlyStaged: return .uncommitted(.partly)
            default: return .uncommitted(nil)
            }
        }
    }

    private static func short(_ sha: String) -> String {
        String(sha.prefix(shortShaLength))
    }

    private func set(_ chip: Chip, for hunk: Int) {
        let shown = chips[hunk]
        resolved[hunk] = chip
        if shown != chip { onChange(hunk) }
    }

    private func track(_ task: Task<Void, Never>) {
        tasks.append(task)
    }
}
