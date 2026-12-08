import Combine
import Foundation

/// Whether `rg` exists on each host, learned once and shared by every search model on that host.
/// A host without it is searched with git grep straight away (no failed rg launch per search)
/// until `forget(_:)` makes the next search ask again.
public final class LeoRipgrepAvailability: @unchecked Sendable {
    private let lock = NSLock()
    private var known: [String: Bool] = [:]

    public init() {}

    /// Nil until a search has found out.
    public func status(for host: String) -> Bool? { lock.withLock { known[host] } }
    public func record(_ isAvailable: Bool, for host: String) { lock.withLock { known[host] = isAvailable } }
    public func forget(_ host: String) { _ = lock.withLock { known.removeValue(forKey: host) } }
}

/// What the user typed into the search navigator.
public struct LeoProjectSearchInput: Equatable, Sendable {
    public var pattern = ""
    public var isRegex = false
    public var matchCase = false
    public var wholeWord = false
    /// "macos/**, docs/**": comma separated globs.
    public var includeText = ""
    public var excludeText = ""
    public var replacement = ""
    public var preserveCase = false

    public init() {}

    /// The search these fields ask for. The replacement is not part of it.
    public var query: LeoSearchQuery {
        LeoSearchQuery(
            pattern: pattern, isRegex: isRegex, matchCase: matchCase, wholeWord: wholeWord,
            includeGlobs: LeoSearchGlobs.parse(includeText), excludeGlobs: LeoSearchGlobs.parse(excludeText))
    }
}

public enum LeoProjectSearchPhase: Equatable, Sendable {
    /// Nothing typed.
    case idle
    /// The query changed and the debounce is still waiting.
    case pending
    case searching
    /// The search ended, with results, with none, or with a `problem`.
    case finished
}

/// Why a search shows no (or partial) results instead of a normal outcome.
public enum LeoProjectSearchProblem: Equatable, Sendable {
    /// The engine rejected the pattern; carries its message. Shown under the query field.
    case invalidPattern(String)
    /// No rg on the host and no repository to fall back to git grep in.
    case ripgrepMissing(machine: String)
    /// The machine can't be reached; search and replace are disabled with this reason.
    case offline(String)
    case failed(String)

    public var message: String {
        switch self {
        case .invalidPattern(let message), .offline(let message), .failed(let message): message
        case .ripgrepMissing(let machine): "Install ripgrep on \(machine) to search this folder"
        }
    }
}

/// One row's project search: the fields, the running search and its results.
///
/// Every change to the query (not to the replacement) clears the results at once, cancels the
/// running search (which stops its command on the host) and, after the debounce, starts the next.
/// Results, errors and the summary belong to the search that produced them: whatever a superseded
/// search still delivers is dropped, and its cancellation is never shown as an error.
@MainActor public final class LeoProjectSearchModel: ObservableObject {
    public static let icuReplaceMessage = "This pattern works for search but not for replace (ICU regex)"

    @Published public var input = LeoProjectSearchInput() {
        didSet { inputChanged(from: oldValue) }
    }
    /// Set while the machine is unreachable: no search runs and Replace is disabled. Clearing it
    /// runs the query that is typed.
    @Published public var offlineReason: String? {
        didSet { offlineReasonChanged(from: oldValue) }
    }

    @Published public private(set) var files: [LeoSearchFileResult] = []
    @Published public private(set) var phase = LeoProjectSearchPhase.idle
    @Published public private(set) var summary: LeoSearchSummary?
    @Published public private(set) var problem: LeoProjectSearchProblem?
    @Published public private(set) var collapsed: Set<String> = []
    @Published public private(set) var deleted: Set<String> = []

    private let workspace: LeoGitWorkspace
    private let hostID: String
    private let machineName: String
    private let ripgrep: LeoRipgrepAvailability
    private let debounce: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let now: @Sendable () -> ContinuousClock.Instant
    private let locale: Locale

    private var task: Task<Void, Never>?
    private var generation = 0
    private var patternFailsInICU = false

    public init(
        workspace: LeoGitWorkspace, hostID: String, machineName: String,
        ripgrep: LeoRipgrepAvailability = LeoRipgrepAvailability(),
        debounce: Duration = .milliseconds(250),
        sleep: @escaping @Sendable (Duration) async throws -> Void,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
        locale: Locale = .current
    ) {
        self.workspace = workspace
        self.hostID = hostID
        self.machineName = machineName
        self.ripgrep = ripgrep
        self.debounce = debounce
        self.sleep = sleep
        self.now = now
        self.locale = locale
    }

    // MARK: Results

    public var matchCount: Int { files.reduce(0) { $0 + $1.matches.count } }
    public var fileCount: Int { files.count }

    /// "9 results in 5 files", or "No results" once a search came back empty.
    public var resultsText: String? {
        if !files.isEmpty {
            return "\(count(matchCount, "result")) in \(count(fileCount, "file"))"
        }
        return phase == .finished && problem == nil ? "No results" : nil
    }

    /// Set when the search stopped at a cap, so the list is not everything.
    public var truncationMessage: String? {
        guard summary?.isTruncated == true else { return nil }
        let what = matchCount >= LeoSearchQuery.maxMatches
            ? "\(number(LeoSearchQuery.maxMatches)) matches" : "\(number(LeoSearchQuery.maxFiles)) files"
        return "Showing the first \(what), refine the search"
    }

    /// "Searched 1,284 files on Dionysus with ripgrep · 0.3 s".
    public var footerText: String? {
        guard let summary else { return nil }
        let searched = summary.searchedFiles.map { " \(count($0, "file"))" } ?? ""
        let engine = summary.engine == .ripgrep ? "ripgrep" : "git grep"
        return "Searched\(searched) on \(machineName) with \(engine) · \(seconds(summary.elapsed))"
    }

    public var areAllCollapsed: Bool {
        !files.isEmpty && files.allSatisfy { collapsed.contains($0.path) }
    }

    // MARK: Replace All

    /// Files Replace All may touch: not struck through as deleted, and with a path it can name.
    private var replaceableFiles: [LeoSearchFileResult] {
        files.filter { !$0.pathIsLossy && !deleted.contains($0.path) }
    }

    /// "Replace All · 9 in 5 Files", from the engine's counts (the confirmation sheet recounts
    /// with the planner on the real content). Nil when there is nothing to replace.
    public var replaceLabel: String? {
        let replaceable = replaceableFiles
        guard !replaceable.isEmpty else { return nil }
        let matches = replaceable.reduce(0) { $0 + $1.matches.count }
        return "Replace All · \(number(matches)) in \(count(replaceable.count, "File"))"
    }

    public var replaceDisabledReason: String? {
        if let offlineReason { return offlineReason }
        if case .offline(let reason) = problem { return reason }
        return patternFailsInICU ? Self.icuReplaceMessage : nil
    }

    /// Replace All is offered only on a finished search, and never on partial results.
    public var canReplaceAll: Bool {
        phase == .finished && problem == nil && replaceDisabledReason == nil && !replaceableFiles.isEmpty
    }

    /// The list stops at a cap: Replace All would not cover every match of the query.
    public var replaceIsPartial: Bool { summary?.isTruncated == true }

    // MARK: Actions

    public func toggleCollapsed(_ path: String) {
        if collapsed.contains(path) { collapsed.remove(path) } else { collapsed.insert(path) }
    }

    public func collapseAll() { collapsed = Set(files.map(\.path)) }
    public func expandAll() { collapsed = [] }

    /// A result's file no longer exists (found when opening it): it is struck through and
    /// skipped by Replace until the next search.
    public func markDeleted(_ path: String) { deleted.insert(path) }
    public func isDeleted(_ path: String) -> Bool { deleted.contains(path) }

    /// Searches now (Return in the query field), without waiting out the debounce.
    public func submit() { schedule(debounced: false) }

    /// Forgets that this host lacks ripgrep and searches again (after installing it).
    public func recheckRipgrep() {
        ripgrep.forget(hostID)
        schedule(debounced: false)
    }

    /// Stops any running search, for when the navigator closes.
    public func cancel() {
        generation += 1
        task?.cancel()
        task = nil
    }

    /// Waits for the pending or running search to end (tests and fixtures).
    public func settled() async {
        await task?.value
    }

    // MARK: Transitions

    private func inputChanged(from old: LeoProjectSearchInput) {
        guard input.query != old.query else { return }
        schedule(debounced: true)
    }

    private func offlineReasonChanged(from old: String?) {
        guard offlineReason != old else { return }
        if let offlineReason {
            let wasRunning = phase == .pending || phase == .searching
            if wasRunning {
                cancel()
                resetResults()
                phase = .idle
            }
            problem = .offline(offlineReason)
        } else {
            if case .offline = problem { problem = nil }
            schedule(debounced: true)
        }
    }

    private func resetResults() {
        files = []
        summary = nil
        problem = nil
        deleted = []
    }

    private func schedule(debounced: Bool) {
        cancel()
        resetResults()
        let query = input.query
        guard !query.pattern.isEmpty else {
            patternFailsInICU = false
            phase = .idle
            return
        }
        patternFailsInICU = query.isRegex && !LeoReplacePlanner.canReplace(query)
        if let offlineReason {
            problem = .offline(offlineReason)
            phase = .idle
            return
        }
        phase = .pending
        let id = generation
        let wait = debounced ? debounce : nil
        let sleep = sleep
        task = Task { [weak self] in
            if let wait {
                do { try await sleep(wait) } catch { return }
            }
            await self?.run(query, id: id)
        }
    }

    private func run(_ query: LeoSearchQuery, id: Int) async {
        guard id == generation, !Task.isCancelled else { return }
        phase = .searching
        let knownMissing = ripgrep.status(for: hostID) == false
        let stream = workspace.searchStream(query, useRipgrep: !knownMissing, now: now)
        do {
            for try await update in stream {
                guard id == generation, !Task.isCancelled else { return }
                switch update {
                case .file(let file):
                    files.append(file)
                case .finished(let finished):
                    summary = finished
                    ripgrep.record(finished.engine == .ripgrep, for: hostID)
                }
            }
            guard id == generation, !Task.isCancelled else { return }
            phase = .finished
        } catch {
            // A superseded search ends in `.cancelled` or whatever its host did meanwhile: not news.
            guard id == generation, !Task.isCancelled else { return }
            phase = .finished
            problem = classify(error, for: query)
        }
    }

    // MARK: Errors

    private func classify(_ error: any Error, for query: LeoSearchQuery) -> LeoProjectSearchProblem {
        switch error as? LeoGitError {
        case .command(.toolMissing("rg")):
            ripgrep.record(false, for: hostID)
            return .ripgrepMissing(machine: machineName)
        case .command(.disconnected):
            return .offline("\(machineName) is offline")
        case .command(.timedOut):
            return .failed("The search timed out")
        // rg exits 2 for a pattern it rejects, before searching; git grep exits 128.
        case .failed(let status, let stderr) where query.isRegex && (status == 2 || status == 128):
            return .invalidPattern(Self.patternMessage(stderr))
        case .failed(let status, let stderr):
            return .failed(Self.firstLine(of: stderr) ?? "The search failed (exit \(status))")
        case .some(let other):
            return .failed("\(other)")
        case nil:
            return .failed("\(error)")
        }
    }

    /// rg explains a bad pattern in its last `error:` line (the first just says "regex parse
    /// error"); git grep's single `fatal:` line is the message.
    static func patternMessage(_ stderr: String) -> String {
        let lines = stderr.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        if let explanation = lines.last(where: { $0.hasPrefix("error: ") }) {
            return String(explanation.dropFirst("error: ".count))
        }
        guard let first = lines.first(where: { !$0.isEmpty }) else { return "Invalid regular expression" }
        return first.hasPrefix("fatal: ") ? String(first.dropFirst("fatal: ".count)) : first
    }

    private static func firstLine(of text: String) -> String? {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    // MARK: Formatting

    private func number(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
    }

    private func count(_ value: Int, _ noun: String) -> String {
        "\(number(value)) \(noun)\(value == 1 ? "" : "s")"
    }

    /// "0.3 s" up to ten seconds, then whole seconds.
    private func seconds(_ duration: Duration) -> String {
        let value = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        let digits = value < 10 ? 1 : 0
        return "\(value.formatted(.number.precision(.fractionLength(digits)).locale(locale))) s"
    }
}
