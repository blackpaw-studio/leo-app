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
        private(set) var environments: [[String: String]] = []
        init(_ replies: [String: Reply]) { self.replies = replies }

        func run(executable: String, arguments: [String], timeout: TimeInterval) async throws -> LeoProcessResult {
            try await run(executable: executable, arguments: arguments, environment: [:], timeout: timeout)
        }

        func run(executable: String, arguments: [String], environment: [String: String], timeout: TimeInterval) async throws -> LeoProcessResult {
            lock.lock(); calls.append([executable] + arguments); environments.append(environment); lock.unlock()
            guard let reply = replies[arguments.joined(separator: " ")] else {
                throw LeoDaemonError.transport("timed out")
            }
            return LeoProcessResult(stdout: Data(reply.out.utf8), stderr: Data(reply.err.utf8), status: reply.status)
        }
    }

    private func detect(_ id: LeoHarness, installed: Bool = true, _ replies: [String: FakeRunner.Reply]) async -> LeoHarnessStatus {
        let runner = FakeRunner(replies)
        let detector = LeoHarnessDetector(runner: runner, resolve: { name, _ in installed ? "/bin/\(name)" : nil })
        return await detector.status(of: id)
    }

    @Test func claudeExit1LoggedInFalseIsNotSignedIn() async {
        let status = await detect(.claude, [
            "--version": .init(status: 0, out: "2.1.330 (Claude Code)\n"),
            "auth status": .init(status: 1, out: #"{"loggedIn":false}"#),
        ])
        #expect(status == .notSignedIn(version: "2.1.330"))
    }

    @Test func claudeLoggedInIsReady() async {
        let status = await detect(.claude, [
            "--version": .init(status: 0, out: "2.1.330 (Claude Code)\n"),
            "auth status": .init(status: 0, out: #"{"loggedIn": true, "authMethod":"claude.ai"}"#),
        ])
        #expect(status == .ready(version: "2.1.330"))
    }

    @Test func missingBinaryIsNotInstalled() async {
        #expect(await detect(.codex, installed: false, [:]) == .notInstalled)
    }

    @Test func codexStatuses() async {
        let v = FakeRunner.Reply(status: 0, out: "codex-cli 0.9.1\n")
        #expect(await detect(.codex, ["--version": v, "login status": .init(status: 0, out: "Logged in using ChatGPT\n")]) == .ready(version: "0.9.1"))
        #expect(await detect(.codex, ["--version": v, "login status": .init(status: 1, out: "", err: "Not logged in\n")]) == .notSignedIn(version: "0.9.1"))
        #expect(await detect(.codex, ["--version": v, "login status": .init(status: 2, out: "boom")]) == .unknown(version: "0.9.1"))
    }

    @Test func opencodeCountsCredentialsThroughAnsi() async {
        let v = FakeRunner.Reply(status: 0, out: "1.4.0\n")
        let key = "auth list"
        #expect(await detect(.opencode, ["--version": v, key: .init(status: 0, out: "\u{1B}[0m1 credentials\u{1B}[0m\n")]) == .ready(version: "1.4.0"))
        #expect(await detect(.opencode, ["--version": v, key: .init(status: 0, out: "0 credentials\n")]) == .notSignedIn(version: "1.4.0"))
        #expect(await detect(.opencode, ["--version": v, key: .init(status: 0, out: "huh\n")]) == .unknown(version: "1.4.0"))
    }

    @Test func piAnyReadyProviderIsReady() async {
        var replies: [String: FakeRunner.Reply] = ["--version": .init(status: 0, out: "0.7.2\n")]
        for p in LeoHarnessDetector.piProviders {
            replies["auth check --provider \(p) --no-refresh --json"] =
                .init(status: 0, out: p == "openai" ? #"{"status":"ready"}"# : #"{"status":"not_ready","reason":"credentials_not_configured"}"#)
        }
        #expect(await detect(.pi, replies) == .ready(version: "0.7.2"))
    }

    @Test func piAllNotReadyIsNotSignedInAndOddOutputIsUnknown() async {
        var notReady: [String: FakeRunner.Reply] = ["--version": .init(status: 0, out: "0.7.2\n")]
        var odd = notReady
        for p in LeoHarnessDetector.piProviders {
            let key = "auth check --provider \(p) --no-refresh --json"
            notReady[key] = .init(status: 1, out: #"{"status":"not_ready","reason":"credentials_not_configured"}"#)
            odd[key] = .init(status: 0, out: "???")
        }
        #expect(await detect(.pi, notReady) == .notSignedIn(version: "0.7.2"))
        #expect(await detect(.pi, odd) == .unknown(version: "0.7.2"))
    }

    @Test func antigravityIsAlwaysUnknownAndUsesAgy() async {
        let runner = FakeRunner(["--version": .init(status: 0, out: "agy 0.3.0\n")])
        let detector = LeoHarnessDetector(runner: runner, resolve: { name, _ in "/bin/\(name)" })
        #expect(await detector.status(of: .antigravity) == .unknown(version: "0.3.0"))
        #expect(runner.calls.allSatisfy { $0[0] == "/bin/agy" })
        #expect(runner.calls.count == 1)
    }

    @Test func aTimedOutProbeIsUnknown() async {
        let status = await detect(.claude, ["--version": .init(status: 0, out: "2.1.330\n")])
        #expect(status == .unknown(version: "2.1.330"))
    }

    @Test func detectAllCoversEveryHarness() async {
        let runner = FakeRunner([:])
        let detector = LeoHarnessDetector(runner: runner, resolve: { name, _ in name == "codex" ? "/bin/codex" : nil })
        let all = await detector.detectAll()
        #expect(Set(all.keys) == Set(LeoHarness.allCases))
        #expect(all[.claude] == .notInstalled)
        #expect(all[.codex] == .unknown(version: nil))
    }

    @Test func probesGetTheBinaryDirectoryThenTheLoginPath() async {
        let runner = FakeRunner(["--version": .init(status: 0, out: "2.1.330\n"), "auth status": .init(status: 0, out: #"{"loggedIn":true}"#)])
        let detector = LeoHarnessDetector(
            runner: runner, resolve: { name, _ in "/opt/node/bin/\(name)" }, loginPath: { "/login/a:/login/b" }, home: "/Users/e")
        _ = await detector.status(of: .claude)
        let paths = runner.environments.compactMap { $0["PATH"] }
        #expect(paths.count == 2)
        for path in paths {
            let parts = path.split(separator: ":").map(String.init)
            #expect(parts.first == "/opt/node/bin")
            #expect(parts.contains("/login/a") && parts.contains("/login/b"))
        }
    }

    @Test func detectAllAsksForTheLoginPathOnce() async {
        final class Counter: @unchecked Sendable { let lock = NSLock(); var n = 0; func bump() { lock.lock(); n += 1; lock.unlock() } }
        let counter = Counter()
        let detector = LeoHarnessDetector(runner: FakeRunner([:]), resolve: { _, _ in nil }, loginPath: { counter.bump(); return "/x" })
        _ = await detector.detectAll()
        #expect(counter.n == 1)
    }

    @Test func liveResolverChecksFixedDirectoriesThenTheLoginPath() {
        let present: Set<String> = ["/Users/e/.local/bin/claude", "/login/bin/codex", "/opt/homebrew/bin/pi", "/login/bin/pi"]
        let resolve = LeoHarnessDetector.liveResolver(home: "/Users/e", isExecutable: { present.contains($0) })
        #expect(resolve("claude", nil) == "/Users/e/.local/bin/claude")
        #expect(resolve("codex", "/login/bin:/usr/bin") == "/login/bin/codex")
        #expect(resolve("pi", "/login/bin") == "/opt/homebrew/bin/pi", "fixed directories win")
        #expect(resolve("opencode", "/login/bin") == nil)
        #expect(resolve("codex", "relative/bin") == nil, "relative PATH entries are ignored")
    }

    @Test func resolverOverrideReplacesEveryOtherDirectory() {
        let present: Set<String> = ["/stubs/claude", "/opt/homebrew/bin/pi", "/login/bin/codex", "/Users/e/.local/bin/opencode"]
        let resolve = LeoHarnessDetector.liveResolver(home: "/Users/e", directories: ["/stubs", "relative"], isExecutable: { present.contains($0) })
        #expect(resolve("claude", "/login/bin") == "/stubs/claude")
        #expect(resolve("pi", "/login/bin") == nil, "the fixed directories are not searched")
        #expect(resolve("codex", "/login/bin") == nil, "the login PATH is not searched")
        #expect(resolve("opencode", nil) == nil)
    }

    @Test func overrideDirectoriesComeFromTheEnvironmentInDebugOnly() {
        let env = ["LEO_SETUP_HARNESS_DIRS": "/a:/b"]
        #expect(LeoHarnessDetector.overrideDirectories(environment: env, isDebugBuild: true) == ["/a", "/b"])
        #expect(LeoHarnessDetector.overrideDirectories(environment: env, isDebugBuild: false) == nil)
        #expect(LeoHarnessDetector.overrideDirectories(environment: [:], isDebugBuild: true) == nil)
        #expect(LeoHarnessDetector.overrideDirectories(environment: ["LEO_SETUP_HARNESS_DIRS": ""], isDebugBuild: true) == [])
    }
}
