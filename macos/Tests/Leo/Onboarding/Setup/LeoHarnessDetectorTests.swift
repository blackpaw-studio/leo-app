import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoHarnessDetectorTests {
    /// Answers by the joined arguments; unknown invocations throw, like a timeout.
    private final class FakeRunner: LeoProcessRunning, @unchecked Sendable {
        struct Reply { let status: Int32; let out: String; var err = "" }
        private let lock = NSLock()
        private var replies: [String: Reply]
        private(set) var calls: [[String]] = []
        init(_ replies: [String: Reply]) { self.replies = replies }

        func run(executable: String, arguments: [String], timeout: TimeInterval) async throws -> LeoProcessResult {
            lock.lock(); calls.append([executable] + arguments); lock.unlock()
            guard let reply = replies[arguments.joined(separator: " ")] else {
                throw LeoDaemonError.transport("timed out")
            }
            return LeoProcessResult(stdout: Data(reply.out.utf8), stderr: Data(reply.err.utf8), status: reply.status)
        }
    }

    private func detect(_ id: LeoHarnessID, installed: Bool = true, _ replies: [String: FakeRunner.Reply]) async -> LeoHarnessStatus {
        let runner = FakeRunner(replies)
        let detector = LeoHarnessDetector(runner: runner, resolve: { installed ? "/bin/\($0)" : nil })
        return await detector.status(of: id)
    }

    @Test func claudeExit1LoggedInFalseIsNotSignedIn() async {
        let status = await detect(.claude, [
            "--version": .init(status: 0, out: "2.1.330 (Claude Code)\n"),
            "auth status": .init(status: 1, out: #"{"loggedIn":false}"#),
        ])
        #expect(status == .notSignedIn("2.1.330"))
    }

    @Test func claudeLoggedInIsReady() async {
        let status = await detect(.claude, [
            "--version": .init(status: 0, out: "2.1.330 (Claude Code)\n"),
            "auth status": .init(status: 0, out: #"{"loggedIn": true, "authMethod":"claude.ai"}"#),
        ])
        #expect(status == .ready("2.1.330"))
    }

    @Test func missingBinaryIsNotInstalled() async {
        #expect(await detect(.codex, installed: false, [:]) == .notInstalled)
    }

    @Test func codexStatuses() async {
        let v = FakeRunner.Reply(status: 0, out: "codex-cli 0.9.1\n")
        #expect(await detect(.codex, ["--version": v, "login status": .init(status: 0, out: "Logged in using ChatGPT\n")]) == .ready("0.9.1"))
        #expect(await detect(.codex, ["--version": v, "login status": .init(status: 1, out: "", err: "Not logged in\n")]) == .notSignedIn("0.9.1"))
        #expect(await detect(.codex, ["--version": v, "login status": .init(status: 2, out: "boom")]) == .unknown("0.9.1"))
    }

    @Test func opencodeCountsCredentialsThroughAnsi() async {
        let v = FakeRunner.Reply(status: 0, out: "1.4.0\n")
        let key = "NO_COLOR=1 /bin/opencode auth list"
        #expect(await detect(.opencode, ["--version": v, key: .init(status: 0, out: "\u{1B}[0m1 credentials\u{1B}[0m\n")]) == .ready("1.4.0"))
        #expect(await detect(.opencode, ["--version": v, key: .init(status: 0, out: "0 credentials\n")]) == .notSignedIn("1.4.0"))
        #expect(await detect(.opencode, ["--version": v, key: .init(status: 0, out: "huh\n")]) == .unknown("1.4.0"))
    }

    @Test func piAnyReadyProviderIsReady() async {
        var replies: [String: FakeRunner.Reply] = ["--version": .init(status: 0, out: "0.7.2\n")]
        for p in LeoHarnessDetector.piProviders {
            replies["auth check --provider \(p) --no-refresh --json"] =
                .init(status: 0, out: p == "openai" ? #"{"status":"ready"}"# : #"{"status":"not_ready","reason":"credentials_not_configured"}"#)
        }
        #expect(await detect(.pi, replies) == .ready("0.7.2"))
    }

    @Test func piAllNotReadyIsNotSignedInAndOddOutputIsUnknown() async {
        var notReady: [String: FakeRunner.Reply] = ["--version": .init(status: 0, out: "0.7.2\n")]
        var odd = notReady
        for p in LeoHarnessDetector.piProviders {
            let key = "auth check --provider \(p) --no-refresh --json"
            notReady[key] = .init(status: 1, out: #"{"status":"not_ready","reason":"credentials_not_configured"}"#)
            odd[key] = .init(status: 0, out: "???")
        }
        #expect(await detect(.pi, notReady) == .notSignedIn("0.7.2"))
        #expect(await detect(.pi, odd) == .unknown("0.7.2"))
    }

    @Test func antigravityIsAlwaysUnknownAndUsesAgy() async {
        let runner = FakeRunner(["--version": .init(status: 0, out: "agy 0.3.0\n")])
        let detector = LeoHarnessDetector(runner: runner, resolve: { "/bin/\($0)" })
        #expect(await detector.status(of: .antigravity) == .unknown("0.3.0"))
        #expect(runner.calls.allSatisfy { $0[0] == "/bin/agy" })
        #expect(runner.calls.count == 1)
    }

    @Test func aTimedOutProbeIsUnknown() async {
        let status = await detect(.claude, ["--version": .init(status: 0, out: "2.1.330\n")])
        #expect(status == .unknown("2.1.330"))
    }

    @Test func detectAllCoversEveryHarness() async {
        let runner = FakeRunner([:])
        let detector = LeoHarnessDetector(runner: runner, resolve: { $0 == "codex" ? "/bin/codex" : nil })
        let all = await detector.detectAll()
        #expect(Set(all.keys) == Set(LeoHarnessID.allCases))
        #expect(all[.claude] == .notInstalled)
        #expect(all[.codex] == .unknown(nil))
    }
}
