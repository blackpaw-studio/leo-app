import Foundation
import Testing

@testable import LeoKit

/// `LeoGitWorkspace.searchStream` against scripted output. A search that fails to stop at a cap
/// would wait on a `.hang` step forever, so the suite has a time limit.
@Suite(.timeLimit(.minutes(1)))
struct LeoSearchStreamTests {
    typealias Step = LeoScriptedStreamRunner.Step

    static let version = "git version 2.47.0\n"

    // MARK: Output builders

    /// One file's `begin`, `match` and `end` records, one match per line.
    static func rgFile(_ name: String, matches: Int) -> String {
        let path = #"{"text":"./\#(name)"}"#
        var lines = [#"{"type":"begin","data":{"path":\#(path)}}"#]
        for line in 1...matches {
            lines.append(
                #"{"type":"match","data":{"path":\#(path),"lines":{"text":"x\n"},"line_number":\#(line),"absolute_offset":0,"submatches":[{"match":{"text":"x"},"start":0,"end":1}]}}"#)
        }
        lines.append(#"{"type":"end","data":{"path":\#(path),"binary_offset":null,"stats":{}}}"#)
        return lines.joined(separator: "\n") + "\n"
    }

    static func rgSummary(searches: Int) -> String {
        #"{"data":{"elapsed_total":{"human":"0.01s","nanos":1,"secs":0},"stats":{"searches":\#(searches),"searches_with_match":1}},"type":"summary"}"#
            + "\n"
    }

    /// `git grep -n --column -z` records: one line with "needle" at column 1 per file.
    static func grepLines(_ names: [String]) -> String {
        names.map { "\($0)\u{0}1\u{0}1\u{0}needle here\n" }.joined()
    }

    static func grepMatches(_ names: [String]) -> String {
        names.map { "\($0)\u{0}1\u{0}1\u{0}needle\n" }.joined()
    }

    // MARK: Hosts

    static func host(
        inRepo: Bool = true, rg: [Step], grep: @escaping @Sendable (LeoCommand) -> [Step] = { _ in [.exit(1)] }
    ) -> LeoScriptedStreamRunner {
        LeoScriptedStreamRunner { command in
            switch command.kind {
            case "version": return [.text(version), .exit(0)]
            case "rev-parse": return inRepo ? [.text("/repo\n"), .exit(0)] : [.exit(128, stderr: "fatal: not a git repository")]
            case "rg": return rg
            case "grep": return grep(command)
            default: return [.exit(0)]
            }
        }
    }

    static func workspace(_ runner: LeoScriptedStreamRunner) -> LeoGitWorkspace {
        LeoGitWorkspace(runner: runner, directory: "/repo/sub", versionCache: LeoGitVersionCache(), sleep: { _ in })
    }

    static func collect(
        _ stream: AsyncThrowingStream<LeoSearchUpdate, any Error>
    ) async throws -> (files: [LeoSearchFileResult], summary: LeoSearchSummary?) {
        var files: [LeoSearchFileResult] = []
        var summary: LeoSearchSummary?
        for try await update in stream {
            switch update {
            case .file(let file): files.append(file)
            case .finished(let finished): summary = finished
            }
        }
        return (files, summary)
    }

    static func isRipgrep(_ command: LeoCommand) -> Bool { command.kind == "rg" }

    // MARK: Ripgrep

    @Test func publishesPerFileAsChunksArrive() async throws {
        let gate = LeoTestGate()
        let runner = Self.host(rg: [
            .text(Self.rgFile("a.txt", matches: 1)), .wait(gate), .text(Self.rgFile("b.txt", matches: 2)),
            .text(Self.rgSummary(searches: 2)), .exit(0),
        ])
        var updates = Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "x")).makeAsyncIterator()

        guard case .file(let first) = try await updates.next() else {
            Issue.record("the first file should arrive before the rest of the output")
            return
        }
        #expect(first.path == "a.txt")
        await gate.open()
        guard case .file(let second) = try await updates.next() else {
            Issue.record("expected the second file")
            return
        }
        #expect(second.path == "b.txt")
        #expect(second.matches.count == 2)
        guard case .finished(let summary) = try await updates.next() else {
            Issue.record("expected the summary")
            return
        }
        #expect(summary.engine == .ripgrep)
        #expect(summary.searchedFiles == 2)
        #expect(!summary.isTruncated)
        #expect(try await updates.next() == nil)
        #expect(!runner.wasCancelled(where: Self.isRipgrep), "rg ran to its end")
    }

    @Test func stopsAndCancelsAtMatchCap() async throws {
        let files = (0..<4).map { Self.rgFile("f\($0).txt", matches: 4_000) }
        let runner = Self.host(rg: files.map { Step.text($0) } + [.hang])
        let (results, summary) = try await Self.collect(Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "x")))
        #expect(results.map(\.matches.count) == [4_000, 4_000, 2_000])
        #expect(summary?.isTruncated == true)
        #expect(summary?.searchedFiles == nil, "rg was stopped before its summary")
        #expect(runner.wasCancelled(where: Self.isRipgrep), "rg is stopped at the cap, not left running")
    }

    @Test func stopsAtFileCap() async throws {
        let output = (0...LeoSearchQuery.maxFiles).map { Self.rgFile("f\($0).txt", matches: 1) }.joined()
        let runner = Self.host(rg: [.text(output), .hang])
        let (results, summary) = try await Self.collect(Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "x")))
        #expect(results.count == LeoSearchQuery.maxFiles)
        #expect(summary?.isTruncated == true)
        #expect(runner.wasCancelled(where: Self.isRipgrep))
    }

    @Test func invalidRegexSurfacesStderr() async throws {
        let message = "regex parse error:\n    (\n    ^\nerror: unclosed group"
        let runner = Self.host(rg: [.exit(2, stderr: message)])
        await #expect(throws: LeoGitError.failed(status: 2, stderr: message)) {
            _ = try await Self.collect(Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "(", isRegex: true)))
        }
    }

    @Test func elapsedFromInjectedClock() async throws {
        let base = ContinuousClock.now
        let readings = LeoClockReadings([base, base + .milliseconds(300)])
        let runner = Self.host(rg: [.text(Self.rgFile("a.txt", matches: 1)), .text(Self.rgSummary(searches: 7)), .exit(0)])
        let (_, summary) = try await Self.collect(
            Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "x"), now: { readings.next() }))
        #expect(summary?.elapsed == .milliseconds(300))
        #expect(summary?.searchedFiles == 7)
    }

    // MARK: Fallback

    @Test func rgMissingInRepoFallsBackToGitGrep() async throws {
        let runner = Self.host(rg: [.fail(.toolMissing("rg"))]) { command in
            command.argv.contains("-o")
                ? [.text(Self.grepMatches(["a.txt", "b.txt"])), .exit(0)]
                : [.text(Self.grepLines(["a.txt", "b.txt"])), .exit(0)]
        }
        let (results, summary) = try await Self.collect(Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "needle")))
        #expect(results.map(\.path) == ["a.txt", "b.txt"])
        #expect(results[0].matches[0].ranges == [0..<6])
        #expect(summary?.engine == .gitGrep)
        #expect(summary?.searchedFiles == nil)
        #expect(summary?.isTruncated == false)
        let greps = runner.commands.filter { $0.kind == "grep" }
        #expect(greps.map { $0.argv.contains("-o") } == [false, true])
        #expect(greps.allSatisfy { $0.directory == "/repo/sub" })
    }

    @Test func gitGrepAtCapStopsAndLimitsTheMatchRunToKeptFiles() async throws {
        let names = (0...LeoSearchQuery.maxFiles).map { "f\($0).txt" }
        let kept = Array(names.prefix(LeoSearchQuery.maxFiles))
        let runner = Self.host(rg: [.fail(.toolMissing("rg"))]) { command in
            command.argv.contains("-o")
                ? [.text(Self.grepMatches(kept)), .exit(0)]
                : [.text(Self.grepLines(names)), .hang]
        }
        let (results, summary) = try await Self.collect(
            Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "needle", includeGlobs: ["*.txt"])))
        #expect(results.count == LeoSearchQuery.maxFiles)
        #expect(results.allSatisfy { $0.matches.first?.ranges == [0..<6] })
        #expect(summary?.isTruncated == true)
        #expect(runner.wasCancelled { $0.kind == "grep" && !$0.argv.contains("-o") }, "the lines run is stopped at the cap")
        let matchRun = try #require(runner.commands.last { $0.argv.contains("-o") })
        let pathspecs = Array(matchRun.argv.drop { $0 != "--" }.dropFirst())
        #expect(pathspecs == kept.map { ":(literal)\($0)" })
    }

    @Test func outputCeilingEndsTheSearchAsTruncated() async throws {
        let rgRunner = Self.host(rg: [.text(Self.rgFile("a.txt", matches: 1)), .fail(.outputTooLarge)])
        let (rgFiles, rgSummary) = try await Self.collect(Self.workspace(rgRunner).searchStream(LeoSearchQuery(pattern: "x")))
        #expect(rgFiles.map(\.path) == ["a.txt"])
        #expect(rgSummary?.isTruncated == true)

        let grepRunner = Self.host(rg: [.fail(.toolMissing("rg"))]) { command in
            command.argv.contains("-o")
                ? [.text(Self.grepMatches(["a.txt"])), .exit(0)]
                : [.text(Self.grepLines(["a.txt"])), .fail(.outputTooLarge)]
        }
        let (grepFiles, grepSummary) = try await Self.collect(Self.workspace(grepRunner).searchStream(LeoSearchQuery(pattern: "needle")))
        #expect(grepFiles.map(\.path) == ["a.txt"])
        #expect(grepFiles.first?.matches.first?.ranges == [0..<6])
        #expect(grepSummary?.isTruncated == true)
    }

    @Test func matchRunStopsOnceEveryLineHasItsMatch() async throws {
        let runner = Self.host(rg: [.fail(.toolMissing("rg"))]) { command in
            command.argv.contains("-o")
                ? [.text(Self.grepMatches(["a.txt", "b.txt"])), .hang]
                : [.text(Self.grepLines(["a.txt", "b.txt"])), .exit(0)]
        }
        let (results, summary) = try await Self.collect(Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "needle")))
        #expect(results.map { $0.matches.first?.ranges } == [[0..<6], [0..<6]])
        #expect(summary?.isTruncated == false)
        #expect(runner.wasCancelled { $0.argv.contains("-o") }, "the -o run is stopped once it has told us every line")
    }

    @Test func skippingRipgrepGoesStraightToGitGrep() async throws {
        let runner = Self.host(rg: [.hang]) { command in
            command.argv.contains("-o")
                ? [.text(Self.grepMatches(["a.txt"])), .exit(0)]
                : [.text(Self.grepLines(["a.txt"])), .exit(0)]
        }
        let (results, summary) = try await Self.collect(
            Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "needle"), useRipgrep: false))
        #expect(results.map(\.path) == ["a.txt"])
        #expect(summary?.engine == .gitGrep)
        #expect(!runner.commands.contains(where: Self.isRipgrep))

        let outside = Self.host(inRepo: false, rg: [.hang])
        await #expect(throws: LeoGitError.command(.toolMissing("rg"))) {
            _ = try await Self.collect(Self.workspace(outside).searchStream(LeoSearchQuery(pattern: "x"), useRipgrep: false))
        }
        #expect(!outside.commands.contains(where: Self.isRipgrep))
    }

    @Test func rgMissingOutsideRepoThrowsToolMissing() async throws {
        let runner = Self.host(inRepo: false, rg: [.fail(.toolMissing("rg"))])
        await #expect(throws: LeoGitError.command(.toolMissing("rg"))) {
            _ = try await Self.collect(Self.workspace(runner).searchStream(LeoSearchQuery(pattern: "x")))
        }
        #expect(!runner.commands.contains { $0.kind == "grep" })
    }
}

/// Clock readings handed out in order; the last one repeats.
final class LeoClockReadings: @unchecked Sendable {
    private let lock = NSLock()
    private var readings: [ContinuousClock.Instant]

    init(_ readings: [ContinuousClock.Instant]) { self.readings = readings }

    func next() -> ContinuousClock.Instant {
        lock.withLock { readings.count > 1 ? readings.removeFirst() : readings[0] }
    }
}
