import Darwin
import Foundation
import LeoKit
import Testing

@testable import Ghostty

struct LeoExecProcessTests {
    static let sh = URL(fileURLWithPath: "/bin/sh")
    static let hangGuard = LeoExecTestSupport.hangGuard

    static func run(
        executable: URL = sh, _ arguments: [String], stdin: Data? = nil, timeout: Duration = .seconds(30), limit: Int = 1 << 20
    ) async -> Result<LeoCommandResult, LeoCommandError> {
        await run(LeoExecProcess(), executable: executable, arguments, stdin: stdin, timeout: timeout, limit: limit)
    }

    static func run(
        _ process: LeoExecProcess, executable: URL = sh, _ arguments: [String], stdin: Data? = nil,
        timeout: Duration = .seconds(30), limit: Int = 1 << 20
    ) async -> Result<LeoCommandResult, LeoCommandError> {
        await LeoExecTestSupport.capture { () async throws(LeoCommandError) -> LeoCommandResult in
            try await process.run(
                LeoExecProcess.Request(
                    executable: executable, arguments: arguments, directory: "/", environment: nil, stdin: stdin,
                    timeout: timeout, outputLimit: limit))
        }
    }

    @Test func capturesStdoutStderrAndExitStatus() async throws {
        let result = try #require(await Self.run(["-c", "echo out; echo err >&2; exit 3"]).success)
        #expect(result.stdout == Data("out\n".utf8))
        #expect(result.stderr == "err\n")
        #expect(result.status == 3)
    }

    @Test func stdinIsWrittenThenClosed() async throws {
        let result = try #require(await Self.run(executable: URL(fileURLWithPath: "/bin/cat"), [], stdin: Data("hello".utf8)).success)
        #expect(result.stdout == Data("hello".utf8))
    }

    @Test func aCommandWithoutStdinReadsDevNull() async throws {
        // cat would block forever on an inherited terminal; /dev/null ends it at once.
        let result = try #require(await Self.run(executable: URL(fileURLWithPath: "/bin/cat"), []).success)
        #expect(result.stdout.isEmpty)
        #expect(result.status == 0)
    }

    @Test func aToolThatNeverReadsItsStdinDoesNotKillTheApp() async throws {
        let big = Data(repeating: 0x61, count: 4 << 20)
        let result = try #require(await Self.run(executable: URL(fileURLWithPath: "/usr/bin/true"), [], stdin: big).success)
        #expect(result.status == 0)
    }

    @Test func outputPastTheLimitFailsAndKillsTheProcess() async {
        let result = await Self.run(["-c", "yes | head -c 200000"], limit: 1_000)
        #expect(result.failure == .outputTooLarge)
    }

    @Test func outputExactlyAtTheLimitIsKept() async throws {
        let result = try #require(await Self.run(["-c", "head -c 1000 /dev/zero"], limit: 1_000).success)
        #expect(result.stdout.count == 1_000)
    }

    @Test func stderrIsCappedButDrained() async throws {
        let result = try #require(await Self.run(["-c", "yes err | head -c 3000000 >&2"]).success)
        #expect(result.stderr.utf8.count == LeoExecProcess.stderrLimit)
        #expect(result.status == 0)
    }

    @Test func aMissingExecutableIsALaunchFailure() async {
        let result = await Self.run(executable: URL(fileURLWithPath: "/nonexistent/tool"), [])
        guard case .launchFailed = result.failure else {
            Issue.record("expected launchFailed, got \(result)")
            return
        }
    }

    // MARK: Timeout, stepped by hand

    @Test func timeoutTerminatesTheProcessAndThrowsTimedOut() async throws {
        let manual = LeoManualScheduler()
        let outcome = LeoRunOutcome()
        let run = Task {
            await outcome.set(await Self.run(LeoExecProcess(scheduler: manual.scheduler), ["-c", "exec sleep 30"], timeout: .seconds(2)))
        }
        await awaitCondition(timeout: Self.hangGuard, message: "the run never started") { !manual.delays.isEmpty }
        #expect(manual.delays == [2])

        manual.fireNext()  // the deadline: SIGTERM, which sleep obeys
        await run.value
        #expect(await outcome.value?.failure == .timedOut)
        manual.fireAll()
    }

    @Test func timeoutEscalatesToSIGKILLWhenTheProcessIgnoresSIGTERM() async throws {
        let manual = LeoManualScheduler()
        let outcome = LeoRunOutcome()
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pidFile = directory.appendingPathComponent("pid")
        let script = "trap '' TERM; echo $$ > '\(pidFile.path)'; exec sleep \(Int(Self.hangGuard * 2))"
        let run = Task {
            await outcome.set(await Self.run(LeoExecProcess(scheduler: manual.scheduler), ["-c", script], timeout: .seconds(2)))
        }
        await awaitCondition(timeout: Self.hangGuard, message: "the process never started") { LeoExecTestSupport.pid(in: pidFile) != nil }
        let child = try #require(LeoExecTestSupport.pid(in: pidFile))

        manual.fireNext()  // the deadline: SIGTERM, ignored
        #expect(kill(child, 0) == 0, "the process should have ignored SIGTERM")
        #expect(manual.delays == [1, 2], "SIGKILL after the grace, then giving up on the pipes")

        manual.fireNext()  // the grace period: SIGKILL
        await run.value
        #expect(await outcome.value?.failure == .timedOut)
        manual.fireAll()
    }

    @Test func aGrandchildHoldingThePipesOpenCannotHangTheCaller() async throws {
        let manual = LeoManualScheduler()
        let outcome = LeoRunOutcome()
        // The shell exits at once, but its background child keeps stdout open for a few seconds.
        let run = Task {
            await outcome.set(await Self.run(LeoExecProcess(scheduler: manual.scheduler), ["-c", "sleep 4 & exit 0"], timeout: .seconds(2)))
        }
        await awaitCondition(timeout: Self.hangGuard, message: "the run never started") { !manual.delays.isEmpty }
        manual.fireNext()  // the deadline
        #expect(manual.delays.contains(2), "the forced completion is scheduled")
        manual.fireAll()
        await run.value
        #expect(await outcome.value?.failure == .timedOut)
    }

    // MARK: Cancellation

    @Test func cancellationThrowsCancelledAndKillsTheProcess() async throws {
        let manual = LeoManualScheduler()
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pidFile = directory.appendingPathComponent("pid")
        let script = "echo $$ > '\(pidFile.path)'; exec sleep \(Int(Self.hangGuard * 2))"
        let run = Task { await Self.run(LeoExecProcess(scheduler: manual.scheduler), ["-c", script]) }
        await awaitCondition(timeout: Self.hangGuard, message: "the process never started") { LeoExecTestSupport.pid(in: pidFile) != nil }
        let child = try #require(LeoExecTestSupport.pid(in: pidFile))

        run.cancel()
        #expect(await run.value.failure == .cancelled)
        await awaitCondition(timeout: Self.hangGuard, message: "cancelling should have killed the process") { kill(child, 0) != 0 }
        manual.fireAll()
    }

    @Test func cancelledBeforeTheLaunchNeverStartsAProcess() async {
        let manual = LeoManualScheduler()
        let run = Task {
            while !Task.isCancelled { await Task.yield() }
            return await Self.run(LeoExecProcess(scheduler: manual.scheduler), ["-c", "exec sleep 30"])
        }
        run.cancel()
        #expect(await run.value.failure == .cancelled)
        #expect(manual.delays.isEmpty, "no timeout was scheduled, so nothing was launched")
    }

    // MARK: Process groups

    @Test func cancellingKillsTheWholeProcessGroupNotJustTheLeader() async throws {
        let manual = LeoManualScheduler()
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pidFile = directory.appendingPathComponent("grandchild")
        // The grandchild ignores SIGTERM, so only the escalation to SIGKILL can end it.
        let script = "(trap '' TERM; exec sleep \(Int(Self.hangGuard * 2))) & echo $! > '\(pidFile.path)'; wait"
        let run = Task { await Self.run(LeoExecProcess(scheduler: manual.scheduler), ["-c", script]) }
        await awaitCondition(timeout: Self.hangGuard, message: "the grandchild never started") { LeoExecTestSupport.pid(in: pidFile) != nil }
        let grandchild = try #require(LeoExecTestSupport.pid(in: pidFile))

        run.cancel()
        #expect(await run.value.failure == .cancelled)
        manual.fireNext()  // the grace period: SIGKILL to the group
        await awaitCondition(timeout: Self.hangGuard, message: "the grandchild outlived the cancel") { kill(grandchild, 0) != 0 }
        manual.fireAll()
    }

    @Test func outputPastTheLimitKillsTheWholeGroup() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pidFile = directory.appendingPathComponent("grandchild")
        let script = "sleep \(Int(Self.hangGuard * 2)) & echo $! > '\(pidFile.path)'; while :; do echo xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx; done"
        let result = await Self.run(["-c", script], limit: 1_000)
        #expect(result.failure == .outputTooLarge)
        let grandchild = try #require(LeoExecTestSupport.pid(in: pidFile))
        await awaitCondition(timeout: Self.hangGuard, message: "the grandchild outlived the output-limit kill") { kill(grandchild, 0) != 0 }
    }

    @Test func timeoutEscalationReachesAGrandchildThatIgnoresSIGTERM() async throws {
        let manual = LeoManualScheduler()
        let outcome = LeoRunOutcome()
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pidFile = directory.appendingPathComponent("grandchild")
        let script = "(trap '' TERM; exec sleep \(Int(Self.hangGuard * 2))) & echo $! > '\(pidFile.path)'; wait"
        let run = Task {
            await outcome.set(await Self.run(LeoExecProcess(scheduler: manual.scheduler), ["-c", script], timeout: .seconds(2)))
        }
        await awaitCondition(timeout: Self.hangGuard, message: "the grandchild never started") { LeoExecTestSupport.pid(in: pidFile) != nil }
        let grandchild = try #require(LeoExecTestSupport.pid(in: pidFile))

        manual.fireNext()  // the deadline: SIGTERM to the group, which the grandchild ignores
        #expect(manual.delays == [1, 2])
        manual.fireNext()  // the grace period: SIGKILL to the group
        await awaitCondition(timeout: Self.hangGuard, message: "SIGKILL never reached the grandchild") { kill(grandchild, 0) != 0 }
        await run.value
        #expect(await outcome.value?.failure == .timedOut)
        manual.fireAll()
    }

    // MARK: Release

    @Test func aCompletedRunIsReleasedBeforeItsDeadline() async throws {
        let manual = LeoManualScheduler()
        let created = LeoWeakBox()
        let process = LeoExecProcess(scheduler: manual.scheduler, onRunCreated: { created.value = $0 })

        let result = try #require(await Self.run(process, ["-c", "echo hi"], timeout: .seconds(3600)).success)
        #expect(result.stdout == Data("hi\n".utf8))
        #expect(manual.delays == [3600], "the deadline is still pending")
        await awaitCondition(timeout: Self.hangGuard, message: "the finished run (and its output buffers) is still held") { created.value == nil }
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/perl")))
    func aTimedOutRunReleasesItsReadersEvenWhenAnEscapedProcessHoldsThePipes() async throws {
        let manual = LeoManualScheduler()
        let created = LeoWeakBox()
        let outcome = LeoRunOutcome()
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pidFile = directory.appendingPathComponent("escaped")
        // The child starts its own session, so killing the group can't reach it; it keeps stdout open.
        let perl = "use POSIX qw(setsid); fork() and exit 0; setsid(); open F, '>', $ARGV[0]; print F $$, qq(\\n); close F; exec 'sleep', '\(Int(Self.hangGuard * 2))'"
        let process = LeoExecProcess(scheduler: manual.scheduler, onRunCreated: { created.value = $0 })
        let run = Task {
            await outcome.set(
                await Self.run(process, executable: URL(fileURLWithPath: "/usr/bin/perl"), ["-e", perl, pidFile.path], timeout: .seconds(2)))
        }
        await awaitCondition(timeout: Self.hangGuard, message: "the escaped process never started") { LeoExecTestSupport.pid(in: pidFile) != nil }
        let escaped = try #require(LeoExecTestSupport.pid(in: pidFile))
        defer { kill(escaped, SIGKILL) }

        manual.fireAll()  // the deadline, then giving up on the pipes
        await run.value
        #expect(await outcome.value?.failure == .timedOut)
        await awaitCondition(timeout: Self.hangGuard, message: "the readers were never ended, so the run is still held") { created.value == nil }
    }

    // MARK: Streaming

    static func stream(
        _ arguments: [String], process: LeoExecProcess = LeoExecProcess(), limit: Int = 1 << 20,
        ceiling: Int = LeoCommandOutputLimit.stream
    ) async -> LeoStreamLog {
        let log = LeoStreamLog()
        await log.consume(
            process.stream(
                LeoExecProcess.Request(
                    executable: sh, arguments: arguments, directory: "/", environment: nil, stdin: nil, timeout: .seconds(30),
                    outputLimit: limit),
                ceiling: ceiling))
        return log
    }

    @Test func aStreamPastItsCeilingFailsAsOutputTooLargeAndKillsTheGroup() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pidFile = directory.appendingPathComponent("grandchild")
        // The grandchild keeps no pipe open, so only a kill of the group can end it early.
        let script = "sleep \(Int(Self.hangGuard * 2)) >/dev/null 2>&1 & echo $! > '\(pidFile.path)'; head -c 200000 /dev/zero"
        let log = await Self.stream(["-c", script], ceiling: 1_000)
        let grandchild = try #require(LeoExecTestSupport.pid(in: pidFile))
        defer { kill(grandchild, SIGKILL) }
        #expect(await log.failure == .outputTooLarge)
        #expect(await log.stdout.count <= 64 * 1024 + 1_000, "reading stops at the chunk that crossed the ceiling")
        await awaitCondition(timeout: Self.hangGuard, message: "the grandchild outlived the ceiling kill") { kill(grandchild, 0) != 0 }
    }

    @Test func aStreamYieldsAllOutputPastTheLimitThenTheExit() async throws {
        let log = await Self.stream(["-c", "head -c 200000 /dev/zero; echo err >&2; exit 3"], limit: 1_000)
        #expect(await log.stdout.count == 200_000, "the output limit does not apply to a stream")
        #expect(await log.exit == .exit(status: 3, stderr: "err\n"))
        #expect(await log.didEnd)
        #expect(await log.failure == nil)
    }

    @Test func aFinishedStreamReleasesItsRun() async throws {
        let manual = LeoManualScheduler()
        let created = LeoWeakBox()
        let process = LeoExecProcess(scheduler: manual.scheduler, onRunCreated: { created.value = $0 })
        let log = await Self.stream(["-c", "echo hi"], process: process)
        #expect(await log.stdout == Data("hi\n".utf8))
        await awaitCondition(timeout: Self.hangGuard, message: "the finished stream's run is still held") { created.value == nil }
    }
}
