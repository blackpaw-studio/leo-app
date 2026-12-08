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
    /// A glob in the Include or Exclude field was rejected (`field` is nil when the engine's
    /// message doesn't say which); carries the message.
    case invalidGlob(field: GlobField?, message: String)
    /// No rg on the host and no repository to fall back to git grep in.
    case ripgrepMissing(machine: String)
    /// The machine can't be reached; search and replace are disabled with this reason.
    case offline(String)
    case failed(String)

    public enum GlobField: Sendable { case include, exclude }

    public var message: String {
        switch self {
        case .invalidPattern(let message), .offline(let message), .failed(let message): message
        case .invalidGlob(_, let message): message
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
    /// `cancel()` ended a search that had already shown results: the list is incomplete.
    @Published public private(set) var isInterrupted = false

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

    /// Occurrences, not rows (VS Code counts the same way): a line with 3 matches adds 3.
    public var matchCount: Int { files.reduce(0) { $0 + $1.occurrences } }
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
        capDescription.map { "Showing the first \($0), refine the search" }
    }

    /// "10,000 matching lines" or "2,000 files": the cap the search stopped at, if it did. The row
    /// cap counts lines, so it is named in lines, whatever the header's occurrence total says.
    private var capDescription: String? {
        guard let summary, summary.isTruncated else { return nil }
        switch summary.cap {
        case .files: return "\(number(LeoSearchQuery.maxFiles)) files"
        case .rows, nil: return "\(number(LeoSearchQuery.maxMatches)) matching lines"
        }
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

    /// "Replace All · 9 in 5 Files": occurrences, as the results header, the preview banner and the
    /// confirmation sheet count them. Nil when there is nothing to replace.
    public var replaceLabel: String? {
        let replaceable = replaceableFiles
        guard !replaceable.isEmpty else { return nil }
        let matches = replaceable.reduce(0) { $0 + $1.occurrences }
        return "Replace All · \(number(matches)) in \(count(replaceable.count, "File"))"
    }

    /// Why Replace is off while the Replace field is empty.
    public static let emptyReplacementReason = "Type a replacement to replace matches"

    public var replaceDisabledReason: String? {
        if let offlineReason { return offlineReason }
        if case .offline(let reason) = problem { return reason }
        if patternFailsInICU { return Self.icuReplaceMessage }
        if let capDescription { return "Results are limited to the first \(capDescription). Narrow the search to replace all." }
        if isInterrupted { return "The search was stopped before it finished. Search again to replace all." }
        if !canReplaceInFile { return Self.emptyReplacementReason }
        return nil
    }

    /// Replace All covers the whole project, so it is offered only on a finished search whose list
    /// is complete: never while results stream in, at a cap, or after `cancel()`. Replacing in a
    /// single file is not limited by this; the app decides that from the file's own results.
    public var canReplaceAll: Bool {
        phase == .finished && problem == nil && replaceDisabledReason == nil && !replaceableFiles.isEmpty
    }

    /// Whether the Replace field says what to write: an empty one replaces nothing, all or in a
    /// file (no preview is shown for it, and deleting every match blind is unsafe).
    public var canReplaceInFile: Bool { !input.replacement.isEmpty }

    /// The list is not every match of the query: it stopped at a cap or was cancelled.
    public var replaceIsPartial: Bool { summary?.isTruncated == true || isInterrupted }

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

    /// Stops any pending or running search, for when the navigator closes. The phase settles:
    /// idle if nothing had arrived, else finished with what did, marked partial.
    public func cancel() {
        let wasRunning = phase == .pending || phase == .searching
        stop()
        guard wasRunning else { return }
        if files.isEmpty {
            phase = .idle
        } else {
            phase = .finished
            isInterrupted = true
        }
    }

    private func stop() {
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
                stop()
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
        isInterrupted = false
    }

    private func schedule(debounced: Bool) {
        stop()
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
        let problem = Self.problem(for: error, query: query, machine: machineName)
        if case .ripgrepMissing = problem { ripgrep.record(false, for: hostID) }
        return problem
    }

    static func problem(for error: any Error, query: LeoSearchQuery, machine: String) -> LeoProjectSearchProblem {
        guard let gitError = error as? LeoGitError else {
            return error is CancellationError ? .failed(interrupted) : .failed("The search failed")
        }
        switch gitError {
        case .command(let command): return problem(for: command, machine: machine)
        case .failed(let status, let stderr): return problem(status: status, stderr: stderr, query: query)
        case .unsafeRepository:
            return .failed("Git won't search this folder on \(machine) because someone else owns it (safe.directory)")
        case .gitMissing: return .failed("Git isn't installed on \(machine)")
        case .gitTooOld: return .failed("The git on \(machine) is too old to search this folder")
        case .notARepository: return .failed("This folder isn't a git repository")
        default: return .failed("The search failed")
        }
    }

    private static let interrupted = "Search was interrupted"

    private static func problem(for error: LeoCommandError, machine: String) -> LeoProjectSearchProblem {
        switch error {
        case .toolMissing("rg"): .ripgrepMissing(machine: machine)
        case .toolMissing(let tool): .failed("\(tool) isn't installed on \(machine)")
        case .disconnected: .offline("\(machine) is offline")
        case .timedOut: .failed("The search timed out on \(machine)")
        // Nothing of ours cancels without the generation moving on, so this is the channel
        // closing under the search (an SSH session that ended without an exit status).
        case .cancelled: .failed(interrupted)
        case .outputTooLarge: .failed("The search produced too much output. Refine the search")
        case .launchFailed(let detail):
            .failed("Couldn't start the search on \(machine)" + (detail.isEmpty ? "" : " (\(detail))"))
        }
    }

    /// A non-zero exit: only stderr that names the regex is an invalid pattern, and one that names
    /// a glob is an invalid glob. rg exits 2 and git grep 128 for many other reasons too.
    private static func problem(status: Int32, stderr: String, query: LeoSearchQuery) -> LeoProjectSearchProblem {
        if let message = patternError(in: stderr) { return .invalidPattern(message) }
        if let glob = globError(in: stderr, query: query) { return glob }
        return .failed(readable(stderr) ?? "The search failed (exit \(status))")
    }

    /// rg's "regex parse error" (explained by its last `error:` line, since the first line only
    /// repeats the category), or git grep's `fatal: -e option, '<pattern>': <reason>`.
    static func patternError(in stderr: String) -> String? {
        let lines = lines(of: stderr)
        if lines.contains(where: { $0.contains("regex parse error") }) {
            guard let explanation = lines.last(where: { $0.hasPrefix("error: ") }) else { return "Invalid regular expression" }
            return String(explanation.dropFirst("error: ".count))
        }
        guard let line = lines.first(where: { $0.hasPrefix("fatal: -e option,") || $0.hasPrefix("fatal: command line,") })
        else { return nil }
        if let reason = line.range(of: "': ", options: .backwards) { return String(line[reason.upperBound...]) }
        return String(line.dropFirst("fatal: ".count))
    }

    /// rg's `error parsing glob '<glob>': <reason>`. An exclude glob reaches rg as `!<glob>`, which
    /// is how the field is told apart; a glob in neither list leaves `field` nil.
    private static func globError(in stderr: String, query: LeoSearchQuery) -> LeoProjectSearchProblem? {
        let marker = "error parsing glob '"
        guard let line = lines(of: stderr).first(where: { $0.contains(marker) }),
              let start = line.range(of: marker),
              let end = line.range(of: "': ", range: start.upperBound..<line.endIndex)
        else { return nil }
        var glob = String(line[start.upperBound..<end.lowerBound])
        let reason = String(line[end.upperBound...])
        let isExclude = glob.hasPrefix("!")
        if isExclude { glob.removeFirst() }
        let field: LeoProjectSearchProblem.GlobField?
        if isExclude {
            field = query.excludeGlobs.contains(glob) ? .exclude : nil
        } else {
            field = query.includeGlobs.contains(glob) ? .include : nil
        }
        return .invalidGlob(field: field, message: "Invalid glob '\(glob)': \(reason)")
    }

    private static func lines(of text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// stderr's first line without the tool's prefix, starting with a capital.
    private static func readable(_ stderr: String) -> String? {
        guard var line = lines(of: stderr).first else { return nil }
        for prefix in ["rg: ", "fatal: ", "error: "] where line.hasPrefix(prefix) {
            line.removeFirst(prefix.count)
            break
        }
        return line.prefix(1).uppercased() + line.dropFirst()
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
