import Foundation
import Testing

@testable import LeoKit

/// A sleep the test releases by hand: it records what was asked for, and a cancelled sleep throws.
final class LeoManualSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<Void, any Error>] = [:]
    private var nextID = 0
    private var asked: [Duration] = []

    var requests: [Duration] { lock.withLock { asked } }
    var pendingCount: Int { lock.withLock { waiting.count } }

    func sleep(_ duration: Duration) async throws {
        lock.withLock { asked.append(duration) }
        let id = lock.withLock { () -> Int in
            nextID += 1
            return nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let cancelledAlready = lock.withLock { () -> Bool in
                    if Task.isCancelled { return true }
                    waiting[id] = continuation
                    return false
                }
                if cancelledAlready { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let pending = lock.withLock { waiting.removeValue(forKey: id) }
            pending?.resume(throwing: CancellationError())
        }
    }

    /// Waits until a debounce is parked, then lets every parked one through.
    @MainActor func release() async {
        await awaitCondition(message: "no debounce was waiting") { pendingCount > 0 }
        let all = lock.withLock { () -> [CheckedContinuation<Void, any Error>] in
            defer { waiting = [:] }
            return Array(waiting.values)
        }
        for continuation in all { continuation.resume() }
    }
}

@MainActor @Suite(.timeLimit(.minutes(1)))
struct LeoProjectSearchModelTests {
    typealias Step = LeoScriptedStreamRunner.Step

    @MainActor struct Rig {
        let model: LeoProjectSearchModel
        let sleeper: LeoManualSleeper
        let runner: LeoScriptedStreamRunner
        let ripgrep: LeoRipgrepAvailability

        var rgPatterns: [String] { runner.commands.filter { $0.kind == "rg" }.compactMap(LeoProjectSearchModelTests.pattern) }

        /// Types `pattern`, lets the debounce through and waits for the search to end.
        func search(_ pattern: String) async {
            model.input.pattern = pattern
            await sleeper.release()
            await model.settled()
        }

        /// Starts a search and returns once its command is running.
        func start(_ pattern: String) async {
            model.input.pattern = pattern
            await sleeper.release()
            await awaitCondition(message: "rg never started for \(pattern)") { rgPatterns.contains(pattern) }
        }
    }

    nonisolated static func pattern(of command: LeoCommand) -> String? {
        command.argv.firstIndex(of: "-e").map { command.argv[$0 + 1] }
    }

    static func rig(
        inRepo: Bool = true, hostID: String = "dionysus", ripgrep: LeoRipgrepAvailability = LeoRipgrepAvailability(),
        readings: LeoClockReadings? = nil,
        rg: @escaping @Sendable (String) -> [Step] = { _ in [.exit(1)] },
        grep: @escaping @Sendable (LeoCommand) -> [Step] = { _ in [.exit(1)] }
    ) -> Rig {
        let runner = LeoScriptedStreamRunner { command in
            switch command.kind {
            case "version": return [.text("git version 2.47.0\n"), .exit(0)]
            case "rev-parse":
                return inRepo ? [.text("/repo\n"), .exit(0)] : [.exit(128, stderr: "fatal: not a git repository")]
            case "rg": return rg(pattern(of: command) ?? "")
            case "grep": return grep(command)
            default: return [.exit(0)]
            }
        }
        let workspace = LeoGitWorkspace(runner: runner, directory: "/repo", versionCache: LeoGitVersionCache(), sleep: { _ in })
        let sleeper = LeoManualSleeper()
        let model = LeoProjectSearchModel(
            workspace: workspace, hostID: hostID, machineName: "Dionysus", ripgrep: ripgrep, debounce: .milliseconds(250),
            sleep: { try await sleeper.sleep($0) }, now: { readings?.next() ?? ContinuousClock.now },
            locale: Locale(identifier: "en_US"))
        return Rig(model: model, sleeper: sleeper, runner: runner, ripgrep: ripgrep)
    }

    /// A file's rg records, then the summary and a clean exit.
    nonisolated static func found(_ files: [(String, Int)], searched: Int = 10) -> [Step] {
        files.map { .text(LeoSearchStreamTests.rgFile($0.0, matches: $0.1)) }
            + [.text(LeoSearchStreamTests.rgSummary(searches: searched)), .exit(0)]
    }

    // MARK: Debounce and cancellation

    @Test func debouncesTypingBy250ms() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        rig.model.input.pattern = "a"
        rig.model.input.pattern = "ab"
        rig.model.input.pattern = "abc"
        #expect(rig.model.phase == .pending)
        await awaitCondition { rig.sleeper.pendingCount > 0 }
        #expect(rig.runner.commands.isEmpty, "nothing runs while the debounce is waiting")
        #expect(rig.sleeper.requests.allSatisfy { $0 == .milliseconds(250) })

        await rig.sleeper.release()
        await rig.model.settled()
        #expect(rig.rgPatterns == ["abc"])
        #expect(rig.model.phase == .finished)
    }

    @Test func newQueryCancelsRunning() async {
        let rig = Self.rig(rg: { $0 == "first" ? [.hang] : Self.found([("second.txt", 1)]) })
        await rig.start("first")
        #expect(rig.model.phase == .searching)

        await rig.search("second")
        #expect(rig.runner.wasCancelled(where: { Self.pattern(of: $0) == "first" }))
        #expect(rig.model.files.map(\.path) == ["second.txt"])
        #expect(rig.model.problem == nil)
    }

    @Test func changingTheQueryClearsOldResultsAtOnce() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        await rig.search("a")
        #expect(rig.model.files.count == 1)

        rig.model.input.matchCase = true
        #expect(rig.model.files.isEmpty, "results of the superseded query must not stay up")
        #expect(rig.model.summary == nil)
        #expect(rig.model.phase == .pending)
    }

    @Test func lateEventsOfASupersededSearchNeverLeak() async {
        let gate = LeoTestGate()
        let rig = Self.rig(rg: {
            $0 == "first" ? [.wait(gate)] + Self.found([("old.txt", 1)]) : Self.found([("new.txt", 1)])
        })
        await rig.start("first")
        await rig.search("second")
        await gate.open()
        for _ in 0..<50 { await Task.yield() }
        #expect(rig.model.files.map(\.path) == ["new.txt"])
        #expect(rig.model.summary?.engine == .ripgrep)
    }

    @Test func errorFromACancelledSearchIsNotReported() async {
        let gate = LeoTestGate()
        let rig = Self.rig(rg: {
            $0 == "first" ? [.wait(gate), .fail(.disconnected)] : Self.found([("new.txt", 1)])
        })
        await rig.start("first")
        await rig.search("second")
        await gate.open()
        for _ in 0..<50 { await Task.yield() }
        #expect(rig.model.problem == nil)
        #expect(rig.model.files.map(\.path) == ["new.txt"])
    }

    @Test func emptyPatternClearsAndRunsNothing() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        await rig.search("a")
        rig.model.input.pattern = ""
        await rig.model.settled()
        #expect(rig.model.phase == .idle)
        #expect(rig.model.files.isEmpty)
        #expect(rig.rgPatterns == ["a"])
    }

    @Test func replacementAloneDoesNotSearchAgain() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        await rig.search("a")
        rig.model.input.replacement = "b"
        rig.model.input.preserveCase = true
        await rig.model.settled()
        #expect(rig.rgPatterns == ["a"])
        #expect(rig.model.files.count == 1)
    }

    @Test func fieldsBecomeTheQuery() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        rig.model.input.isRegex = true
        rig.model.input.matchCase = true
        rig.model.input.wholeWord = true
        rig.model.input.includeText = "macos/**, docs/**"
        rig.model.input.excludeText = "*.{ts,tsx}"
        await rig.search("a")
        let argv = rig.runner.commands.first { $0.kind == "rg" }?.argv ?? []
        #expect(argv.contains("--glob=macos/**") && argv.contains("--glob=docs/**"))
        #expect(argv.contains("--glob=!*.{ts,tsx}"))
        #expect(argv.contains("-w") && !argv.contains("-i") && !argv.contains("-F"))
    }

    // MARK: Hosts without ripgrep

    @Test func rgCheckedOncePerHost() async {
        let cache = LeoRipgrepAvailability()
        let grep: @Sendable (LeoCommand) -> [Step] = { command in
            command.argv.contains("-o")
                ? [.text(LeoSearchStreamTests.grepMatches(["a.txt"])), .exit(0)]
                : [.text(LeoSearchStreamTests.grepLines(["a.txt"])), .exit(0)]
        }
        let first = Self.rig(ripgrep: cache, rg: { _ in [.fail(.toolMissing("rg"))] }, grep: grep)
        await first.search("needle")
        #expect(first.model.summary?.engine == .gitGrep)
        await first.search("needles")
        #expect(first.rgPatterns == ["needle"], "the second search goes straight to git grep")
        #expect(first.model.files.map(\.path) == ["a.txt"])

        let sibling = Self.rig(ripgrep: cache, rg: { _ in [.fail(.toolMissing("rg"))] }, grep: grep)
        await sibling.search("needle")
        #expect(sibling.rgPatterns.isEmpty, "another row on the same host reuses the answer")

        let other = Self.rig(hostID: "hestia", ripgrep: cache, rg: { _ in [.fail(.toolMissing("rg"))] }, grep: grep)
        await other.search("needle")
        #expect(other.rgPatterns == ["needle"], "a different host is checked on its own")
    }

    @Test func fallbackMessageOutsideRepo() async {
        let rig = Self.rig(inRepo: false, rg: { _ in [.fail(.toolMissing("rg"))] })
        await rig.search("needle")
        #expect(rig.model.problem == .ripgrepMissing(machine: "Dionysus"))
        #expect(rig.model.problem?.message == "Install ripgrep on Dionysus to search this folder")
        #expect(rig.model.files.isEmpty)
        #expect(rig.model.phase == .finished)

        await rig.search("needles")
        #expect(rig.rgPatterns == ["needle"], "the host is known to lack rg")
        #expect(rig.model.problem == .ripgrepMissing(machine: "Dionysus"))

        rig.model.recheckRipgrep()
        await rig.model.settled()
        #expect(rig.rgPatterns == ["needle", "needles"], "recheck asks the host again")
    }

    // MARK: Errors

    @Test func invalidRegexInlineNoResults() async {
        let stderr = "rg: regex parse error:\n    (?:(foo)\n    ^\nerror: unclosed group\n"
        let rig = Self.rig(rg: { _ in [.exit(2, stderr: stderr)] })
        rig.model.input.isRegex = true
        await rig.search("(foo")
        #expect(rig.model.problem == .invalidPattern("unclosed group"))
        #expect(rig.model.files.isEmpty)
        #expect(rig.model.phase == .finished)
        #expect(rig.model.summary == nil)
        #expect(!rig.model.canReplaceAll)
    }

    @Test func failureThatIsNotAPatternErrorStaysAFailure() async {
        let rig = Self.rig(rg: { _ in [.exit(2, stderr: "rg: ./x: Permission denied (os error 13)\n")] })
        await rig.search("x")  // literal search: no pattern can be invalid
        #expect(rig.model.problem == .failed("./x: Permission denied (os error 13)"))
    }

    @Test func offlineDisablesWithReason() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        rig.model.offlineReason = "Dionysus is offline"
        rig.model.input.pattern = "a"
        await rig.model.settled()
        #expect(rig.runner.commands.isEmpty)
        #expect(rig.model.problem == .offline("Dionysus is offline"))
        #expect(rig.model.replaceDisabledReason == "Dionysus is offline")
        #expect(!rig.model.canReplaceAll)

        rig.model.offlineReason = nil
        await rig.sleeper.release()
        await rig.model.settled()
        #expect(rig.model.problem == nil)
        #expect(rig.model.files.map(\.path) == ["a.txt"], "coming back online runs the typed query")
    }

    @Test func disconnectDuringSearchShowsOffline() async {
        let rig = Self.rig(rg: { _ in [.text(LeoSearchStreamTests.rgFile("a.txt", matches: 1)), .fail(.disconnected)] })
        await rig.search("a")
        #expect(rig.model.problem == .offline("Dionysus is offline"))
        #expect(rig.model.phase == .finished)
    }

    // MARK: Caps and stats

    /// Rows are capped, occurrences are summed: the message names the cap that stopped the search,
    /// in the unit it counts, even when the occurrence total passes the other cap's number.
    @Test func truncationMessageNamesTheCapThatStoppedTheSearch() async {
        let twoPerLine = #"{"type":"match","data":{"path":{"text":"./a.txt"},"lines":{"text":"xx\n"},"line_number":\#(1),"absolute_offset":0,"submatches":[{"match":{"text":"x"},"start":0,"end":1},{"match":{"text":"x"},"start":1,"end":2}]}}"# + "\n"
        let begin = #"{"type":"begin","data":{"path":{"text":"./a.txt"}}}"# + "\n"
        let end = #"{"type":"end","data":{"path":{"text":"./a.txt"},"binary_offset":null,"stats":{}}}"# + "\n"
        let rows = Self.rig(rg: { _ in [.text(begin + String(repeating: twoPerLine, count: LeoSearchQuery.maxMatches + 1) + end), .hang] })
        await rows.search("x")
        #expect(rows.model.matchCount > LeoSearchQuery.maxMatches, "occurrences pass the row cap")
        #expect(rows.model.truncationMessage == "Showing the first 10,000 matching lines, refine the search")

        // 2,000 files stop the search with more than 10,000 occurrences: still the file cap.
        let subs = (0..<6).map { #"{"match":{"text":"x"},"start":\#($0),"end":\#($0 + 1)}"# }.joined(separator: ",")
        let wide = (0...LeoSearchQuery.maxFiles).map { index -> Step in
            let path = #"{"text":"./f\#(index).txt"}"#
            return .text(#"{"type":"begin","data":{"path":\#(path)}}"# + "\n"
                + #"{"type":"match","data":{"path":\#(path),"lines":{"text":"xxxxxx\n"},"line_number":1,"absolute_offset":0,"submatches":[\#(subs)]}}"# + "\n"
                + #"{"type":"end","data":{"path":\#(path),"binary_offset":null,"stats":{}}}"# + "\n")
        }
        let files = Self.rig(rg: { _ in wide + [.exit(0)] })
        await files.search("x")
        #expect(files.model.matchCount >= LeoSearchQuery.maxMatches)
        #expect(files.model.truncationMessage == "Showing the first 2,000 files, refine the search")
    }

    @Test func truncationMessage() async {
        let matchCap = Self.rig(rg: { _ in [.text(LeoSearchStreamTests.rgFile("a.txt", matches: LeoSearchQuery.maxMatches + 1)), .hang] })
        await matchCap.search("x")
        #expect(matchCap.model.summary?.isTruncated == true)
        #expect(matchCap.model.matchCount == LeoSearchQuery.maxMatches)
        #expect(matchCap.model.truncationMessage == "Showing the first 10,000 matching lines, refine the search")
        #expect(matchCap.model.replaceIsPartial)

        let names = (0...LeoSearchQuery.maxFiles).map { ("f\($0).txt", 1) }
        let fileCap = Self.rig(rg: { _ in Self.found(names) })
        await fileCap.search("x")
        #expect(fileCap.model.fileCount == LeoSearchQuery.maxFiles)
        #expect(fileCap.model.truncationMessage == "Showing the first 2,000 files, refine the search")

        let whole = Self.rig(rg: { _ in Self.found([("a.txt", 2)]) })
        await whole.search("x")
        #expect(whole.model.truncationMessage == nil)
        #expect(!whole.model.replaceIsPartial)
    }

    @Test func resultsText() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 2), ("b.txt", 1)]) })
        #expect(rig.model.resultsText == nil)
        await rig.search("x")
        #expect(rig.model.resultsText == "3 results in 2 files")
        let single = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        await single.search("x")
        #expect(single.model.resultsText == "1 result in 1 file")
    }

    /// 3 matches on line 1 and 1 on line 2 of one file: every count says 4, rows stay 2.
    @Test func everyCountAgreesOnOccurrences() async {
        let path = #"{"text":"./a.txt"}"#
        func record(_ line: Int, _ ranges: [(Int, Int)]) -> String {
            let subs = ranges.map { #"{"match":{"text":"x"},"start":\#($0.0),"end":\#($0.1)}"# }.joined(separator: ",")
            return #"{"type":"match","data":{"path":\#(path),"lines":{"text":"xaxbx\n"},"line_number":\#(line),"absolute_offset":0,"submatches":[\#(subs)]}}"# + "\n"
        }
        let text = #"{"type":"begin","data":{"path":\#(path)}}"# + "\n" + record(1, [(0, 1), (2, 3), (4, 5)]) + record(2, [(0, 1)])
            + #"{"type":"end","data":{"path":\#(path),"binary_offset":null,"stats":{}}}"# + "\n"
        let rig = Self.rig(rg: { _ in [.text(text), .exit(0)] })
        rig.model.input.replacement = "y"
        await rig.search("x")
        #expect(rig.model.files.first?.matches.count == 2)
        #expect(rig.model.resultsText == "4 results in 1 file")
        #expect(rig.model.replaceLabel == "Replace All · 4 in 1 File")
    }

    @Test func footerStatsFromSummary() async {
        let base = ContinuousClock.now
        let readings = LeoClockReadings([base, base + .milliseconds(300)])
        let rg = Self.rig(readings: readings, rg: { _ in Self.found([("a.txt", 1)], searched: 1_284) })
        #expect(rg.model.footerText == nil)
        await rg.search("x")
        #expect(rg.model.footerText == "Searched 1,284 files on Dionysus with ripgrep · 0.3 s")

        let grep = Self.rig(
            readings: LeoClockReadings([base, base + .milliseconds(1_200)]),
            rg: { _ in [.fail(.toolMissing("rg"))] },
            grep: { command in
                command.argv.contains("-o")
                    ? [.text(LeoSearchStreamTests.grepMatches(["a.txt"])), .exit(0)]
                    : [.text(LeoSearchStreamTests.grepLines(["a.txt"])), .exit(0)]
            })
        await grep.search("needle")
        #expect(grep.model.footerText == "Searched on Dionysus with git grep · 1.2 s")
    }

    // MARK: Replace All

    @Test func replaceLabelCounts() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 3), ("b.txt", 1), ("c.txt", 1)]) })
        #expect(rig.model.replaceLabel == nil)
        rig.model.input.replacement = "y"
        await rig.search("x")
        #expect(rig.model.replaceLabel == "Replace All · 5 in 3 Files")
        #expect(rig.model.canReplaceAll)

        rig.model.markDeleted("a.txt")
        #expect(rig.model.replaceLabel == "Replace All · 2 in 2 Files", "a deleted file is skipped by Replace")

        rig.model.markDeleted("b.txt")
        #expect(rig.model.replaceLabel == "Replace All · 1 in 1 File")
        rig.model.markDeleted("c.txt")
        #expect(rig.model.replaceLabel == nil)
        #expect(!rig.model.canReplaceAll)
    }

    @Test func replaceDisabledWhileSearchingAndForIcuOnlyFailures() async {
        let rig = Self.rig(rg: { _ in [.text(LeoSearchStreamTests.rgFile("a.txt", matches: 1)), .hang] })
        await rig.start("x")
        await awaitCondition { rig.model.fileCount == 1 }
        #expect(rig.model.phase == .searching)
        #expect(!rig.model.canReplaceAll, "partial results are never replaced")

        let icu = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        icu.model.input.isRegex = true
        await icu.search(#"(?P<word>\w+)"#)
        #expect(icu.model.replaceDisabledReason == "This pattern works for search but not for replace (ICU regex)")
        #expect(!icu.model.canReplaceAll)
    }

    // MARK: Collapse and deleted files

    @Test func collapseState() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 1), ("b.txt", 1)]) })
        await rig.search("x")
        #expect(!rig.model.areAllCollapsed)
        rig.model.toggleCollapsed("a.txt")
        #expect(rig.model.collapsed == ["a.txt"])
        rig.model.collapseAll()
        #expect(rig.model.areAllCollapsed)
        rig.model.toggleCollapsed("a.txt")
        #expect(rig.model.collapsed == ["b.txt"])
        rig.model.expandAll()
        #expect(rig.model.collapsed.isEmpty)
    }

    /// An empty Replace field replaces nothing: the spec previews nothing for it, and deleting
    /// every match blind is unsafe. The counts stay; Replace is off and says why.
    @Test func emptyReplacementDisablesReplaceWithAReason() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 2)]) })
        await rig.search("x")
        #expect(rig.model.replaceLabel == "Replace All · 2 in 1 File")
        #expect(!rig.model.canReplaceAll)
        #expect(rig.model.replaceDisabledReason == "Type a replacement to replace matches")
        #expect(!rig.model.canReplaceInFile)

        rig.model.input.replacement = "y"
        #expect(rig.model.canReplaceAll)
        #expect(rig.model.replaceDisabledReason == nil)
        #expect(rig.model.canReplaceInFile)
    }

    @Test func deletedMarkClearsWithTheNextSearch() async {
        let rig = Self.rig(rg: { _ in Self.found([("a.txt", 1)]) })
        await rig.search("x")
        rig.model.markDeleted("a.txt")
        #expect(rig.model.isDeleted("a.txt"))
        await rig.search("xy")
        #expect(!rig.model.isDeleted("a.txt"))
    }

    // MARK: Replace All on partial results

    @Test func cappedSearchDisablesReplaceAllWithAReason() async {
        let matchCap = Self.rig(rg: { _ in [.text(LeoSearchStreamTests.rgFile("a.txt", matches: LeoSearchQuery.maxMatches + 1)), .hang] })
        await matchCap.search("x")
        #expect(!matchCap.model.canReplaceAll)
        #expect(
            matchCap.model.replaceDisabledReason
                == "Results are limited to the first 10,000 matching lines. Narrow the search to replace all.")
        #expect(matchCap.model.replaceLabel != nil, "the counts stay; replacing in one file stays the app's call")

        let names = (0...LeoSearchQuery.maxFiles).map { ("f\($0).txt", 1) }
        let fileCap = Self.rig(rg: { _ in Self.found(names) })
        await fileCap.search("x")
        #expect(!fileCap.model.canReplaceAll)
        #expect(
            fileCap.model.replaceDisabledReason
                == "Results are limited to the first 2,000 files. Narrow the search to replace all.")

        let whole = Self.rig(rg: { _ in Self.found([("a.txt", 2)]) })
        whole.model.input.replacement = "y"
        await whole.search("x")
        #expect(whole.model.canReplaceAll)
        #expect(whole.model.replaceDisabledReason == nil)
    }

    // MARK: cancel()

    @Test func cancelSettlesThePhase() async {
        let pending = Self.rig(rg: { _ in [.hang] })
        pending.model.input.pattern = "x"
        pending.model.cancel()
        #expect(pending.model.phase == .idle)

        let empty = Self.rig(rg: { _ in [.hang] })
        await empty.start("x")
        #expect(empty.model.phase == .searching)
        empty.model.cancel()
        #expect(empty.model.phase == .idle, "nothing arrived")
        #expect(empty.model.problem == nil)

        let partial = Self.rig(rg: { _ in [.text(LeoSearchStreamTests.rgFile("a.txt", matches: 1)), .hang] })
        await partial.start("x")
        await awaitCondition { partial.model.fileCount == 1 }
        partial.model.cancel()
        #expect(partial.model.phase == .finished)
        #expect(partial.model.files.map(\.path) == ["a.txt"], "what arrived stays")
        #expect(partial.model.replaceIsPartial)
        #expect(!partial.model.canReplaceAll)
        #expect(partial.model.replaceDisabledReason == "The search was stopped before it finished. Search again to replace all.")
        // The command's stream learns of the cancel when its producer next asks for output or
        // lets go of it, after `cancel()` has already settled the model.
        await awaitCondition(message: "the running rg was never stopped") {
            partial.runner.wasCancelled(where: { Self.pattern(of: $0) == "x" })
        }
    }

    // MARK: Error classification

    @Test func badRegexIsAPatternErrorAndBadGlobIsAGlobError() async {
        let regex = "rg: regex parse error:\n    (?:(foo)\n    ^\nerror: unclosed group\n"
        let rig = Self.rig(rg: { _ in [.exit(2, stderr: regex)] })
        rig.model.input.isRegex = true
        await rig.search("(foo")
        #expect(rig.model.problem == .invalidPattern("unclosed group"))

        let glob = "rg: error parsing glob '[abc': unclosed character class; missing ']'\n"
        let include = Self.rig(rg: { _ in [.exit(2, stderr: glob)] })
        include.model.input.isRegex = true
        include.model.input.includeText = "src/**, [abc"
        await include.search("foo")
        #expect(include.model.problem == .invalidGlob(field: .include, message: "Invalid glob '[abc': unclosed character class; missing ']'"))
        #expect(include.model.files.isEmpty)

        let exclude = Self.rig(rg: { _ in [.exit(2, stderr: "rg: error parsing glob '![abc': unclosed character class; missing ']'\n")] })
        exclude.model.input.excludeText = "[abc"
        await exclude.search("foo")
        #expect(exclude.model.problem == .invalidGlob(field: .exclude, message: "Invalid glob '[abc': unclosed character class; missing ']'"))

        let unknown = Self.rig(rg: { _ in [.exit(2, stderr: glob)] })
        await unknown.search("foo")
        #expect(unknown.model.problem == .invalidGlob(field: nil, message: "Invalid glob '[abc': unclosed character class; missing ']'"))
    }

    @Test func regexModeFailureThatNamesNoPatternStaysAFailure() async {
        let rig = Self.rig(rg: { _ in [.exit(2, stderr: "rg: ./x: Permission denied (os error 13)\n")] })
        rig.model.input.isRegex = true
        await rig.search("x")
        #expect(rig.model.problem == .failed("./x: Permission denied (os error 13)"))
    }

    @Test func gitGrepPatternErrorIsAPatternError() async {
        let rig = Self.rig(
            rg: { _ in [.fail(.toolMissing("rg"))] },
            grep: { _ in [.exit(128, stderr: "fatal: -e option, '(foo': parentheses not balanced\n")] })
        rig.model.input.isRegex = true
        await rig.search("(foo")
        #expect(rig.model.problem == .invalidPattern("parentheses not balanced"))
    }

    @Test func gitGrepExit128OutsideARepoIsNotAPatternError() async {
        let rig = Self.rig(
            rg: { _ in [.fail(.toolMissing("rg"))] },
            grep: { _ in
                [.exit(128, stderr: "fatal: not a git repository (or any of the parent directories): .git\n")]
            })
        rig.model.input.isRegex = true
        await rig.search("foo")
        #expect(rig.model.problem == .failed("Not a git repository (or any of the parent directories): .git"))
    }

    @Test func streamErrorsReadAsSentences() async {
        let launch = Self.rig(rg: { _ in [.fail(.launchFailed("posix_spawn failed"))] })
        await launch.search("x")
        #expect(launch.model.problem == .failed("Couldn't start the search on Dionysus (posix_spawn failed)"))

        let interrupted = Self.rig(rg: { _ in [.fail(.cancelled)] })
        await interrupted.search("x")
        #expect(interrupted.model.problem == .failed("Search was interrupted"), "a cancellation that was not ours")
        #expect(interrupted.model.phase == .finished)
    }

    @Test func mappingsNeverShowEnumText() {
        let query = LeoSearchQuery(pattern: "x")
        let cases: [(any Error, String)] = [
            (LeoGitError.command(.launchFailed("")), "Couldn't start the search on Dionysus"),
            (LeoGitError.command(.timedOut), "The search timed out on Dionysus"),
            (LeoGitError.command(.cancelled), "Search was interrupted"),
            (LeoGitError.command(.outputTooLarge), "The search produced too much output. Refine the search"),
            (LeoGitError.unsafeRepository, "Git won't search this folder on Dionysus because someone else owns it (safe.directory)"),
            (LeoGitError.gitMissing, "Git isn't installed on Dionysus"),
            (LeoGitError.gitTooOld(LeoGitVersion(1, 7, 0)), "The git on Dionysus is too old to search this folder"),
            (LeoGitError.notARepository, "This folder isn't a git repository"),
            (LeoGitError.indexLocked, "The search failed"),
            (CancellationError(), "Search was interrupted"),
            (URLError(.badURL), "The search failed"),
        ]
        for (error, expected) in cases {
            let message = LeoProjectSearchModel.problem(for: error, query: query, machine: "Dionysus").message
            #expect(message == expected, "for \(error)")
            #expect(!message.contains("LeoKit") && !message.contains("command("))
        }
    }
}
