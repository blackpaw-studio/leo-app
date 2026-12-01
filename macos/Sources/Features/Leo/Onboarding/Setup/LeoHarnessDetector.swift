import Foundation
import LeoKit

/// Probes each harness CLI for install state, version and sign-in state.
/// Probes only read; nothing here logs a CLI in or out.
struct LeoHarnessDetector: Sendable {
    static let probeTimeout: TimeInterval = 5
    static let piProviders = ["anthropic", "openai", "google", "openai-codex"]

    let runner: any LeoProcessRunning
    /// Maps a binary name and the login-shell PATH to an absolute path, nil when not installed.
    let resolve: @Sendable (String, String?) -> String?
    /// The login shell's PATH. Spawns a shell, so `detectAll` asks once.
    var loginPath: @Sendable () async -> String? = { nil }
    var home: String = NSHomeDirectory()

    /// Fixed install locations first, then the login-shell PATH: a GUI app doesn't inherit the shell PATH.
    /// `directories` (a DEBUG hook for hermetic runs) replaces both lists.
    static func liveResolver(
        home: String = NSHomeDirectory(), directories: [String]? = nil,
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> @Sendable (String, String?) -> String? {
        { binary, loginPath in
            let searched: [String]
            if let directories {
                searched = directories.filter { $0.hasPrefix("/") }
            } else {
                let fixed = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
                searched = fixed + (loginPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
            }
            return searched.map { "\($0)/\(binary)" }.first(where: isExecutable)
        }
    }

    static let overrideDirectoriesKey = "LEO_SETUP_HARNESS_DIRS"

    /// The directories named by `LEO_SETUP_HARNESS_DIRS` (colon separated), DEBUG builds only. Lets a demo run
    /// see stub CLIs and none of the real ones.
    static func overrideDirectories(
        environment: [String: String] = ProcessInfo.processInfo.environment, isDebugBuild: Bool = LeoSetupLaunchPolicy.isDebugBuild
    ) -> [String]? {
        guard isDebugBuild, let raw = environment[overrideDirectoriesKey] else { return nil }
        return raw.split(separator: ":").map(String.init)
    }

    func detectAll() async -> [LeoHarness: LeoHarnessStatus] {
        let login = await loginPath()
        return await withTaskGroup(of: (LeoHarness, LeoHarnessStatus).self) { group in
            for id in LeoHarness.allCases { group.addTask { (id, await status(of: id, loginPath: login)) } }
            var result: [LeoHarness: LeoHarnessStatus] = [:]
            for await (id, status) in group { result[id] = status }
            return result
        }
    }

    func status(of id: LeoHarness) async -> LeoHarnessStatus {
        await status(of: id, loginPath: await loginPath())
    }

    private func status(of id: LeoHarness, loginPath: String?) async -> LeoHarnessStatus {
        guard let launch = launch(of: id, loginPath: loginPath) else { return .notInstalled }
        let probe = Probe(path: launch.path, environment: launch.environment)
        let version = await probeVersion(probe)
        switch id {
        case .claude: return await auth(version, probe, ["auth", "status"], Self.claude)
        case .codex: return await auth(version, probe, ["login", "status"], Self.codex)
        case .opencode: return await opencode(version, probe)
        case .pi: return await pi(version, probe)
        case .antigravity: return .unknown(version: version)
        }
    }

    /// Where a harness's CLI lives and the environment it needs to run from a GUI app, nil when not installed.
    /// The Sign in sheet runs the login command with it.
    func launch(for id: LeoHarness) async -> (path: String, environment: [String: String])? {
        launch(of: id, loginPath: await loginPath())
    }

    private func launch(of id: LeoHarness, loginPath: String?) -> (path: String, environment: [String: String])? {
        guard let path = resolve(id.binary, loginPath) else { return nil }
        // Node-based CLIs (`#!/usr/bin/env node`) need their own directory and the login PATH.
        let env = [
            "PATH": LeoDaemonEnvironment.merge(captured: nil, loginPath: loginPath, home: home, bundledTerminfo: "")["PATH"] ?? "",
        ]
        return (path, Self.prependingDirectory(of: path, to: env))
    }

    // MARK: probes

    private struct Output { let status: Int32; let text: String }
    private struct Probe { let path: String; let environment: [String: String] }

    private static func prependingDirectory(of path: String, to env: [String: String]) -> [String: String] {
        let dir = (path as NSString).deletingLastPathComponent
        let rest = (env["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0 != dir }
        return env.merging(["PATH": ([dir] + rest).joined(separator: ":")]) { _, new in new }
    }

    private func run(_ probe: Probe, _ args: [String], extraEnvironment: [String: String] = [:]) async -> Output? {
        guard let r = try? await runner.run(
            executable: probe.path, arguments: args,
            environment: probe.environment.merging(extraEnvironment) { _, new in new }, timeout: Self.probeTimeout
        ) else { return nil }
        let text = (String(bytes: r.stdout, encoding: .utf8) ?? "") + "\n" + (String(bytes: r.stderr, encoding: .utf8) ?? "")
        return Output(status: r.status, text: Self.stripANSI(text))
    }

    private func probeVersion(_ probe: Probe) async -> String? {
        guard let out = await run(probe, ["--version"]), out.status == 0 else { return nil }
        let line = out.text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        if let range = line.range(of: #"\d+(\.\d+)+"#, options: .regularExpression) { return String(line[range]) }
        return line.isEmpty ? nil : line
    }

    private func auth(_ version: String?, _ probe: Probe, _ args: [String], _ parse: (Output) -> Bool?) async -> LeoHarnessStatus {
        guard let out = await run(probe, args), let signedIn = parse(out) else { return .unknown(version: version) }
        return signedIn ? .ready(version: version) : .notSignedIn(version: version)
    }

    private static func claude(_ out: Output) -> Bool? {
        let flat = out.text.filter { !$0.isWhitespace }
        if out.status == 0, flat.contains(#""loggedIn":true"#) { return true }
        if flat.contains(#""loggedIn":false"#) { return false }
        return nil
    }

    private static func codex(_ out: Output) -> Bool? {
        if out.text.localizedCaseInsensitiveContains("not logged in") { return false }
        if out.status == 0, out.text.localizedCaseInsensitiveContains("logged in") { return true }
        return nil
    }

    private func opencode(_ version: String?, _ probe: Probe) async -> LeoHarnessStatus {
        guard let out = await run(probe, ["auth", "list"], extraEnvironment: ["NO_COLOR": "1"]) else { return .unknown(version: version) }
        guard out.status == 0,
              let m = out.text.range(of: #"(\d+)\s+credentials?"#, options: .regularExpression),
              let n = Int(out.text[m].prefix(while: \.isNumber))
        else { return .unknown(version: version) }
        return n > 0 ? .ready(version: version) : .notSignedIn(version: version)
    }

    private func pi(_ version: String?, _ probe: Probe) async -> LeoHarnessStatus {
        let outputs = await withTaskGroup(of: Output?.self) { group in
            for p in Self.piProviders {
                group.addTask { await run(probe, ["auth", "check", "--provider", p, "--no-refresh", "--json"]) }
            }
            var all: [Output?] = []
            for await o in group { all.append(o) }
            return all
        }
        let ready = outputs.contains { $0?.text.range(of: #""(status|state)"\s*:\s*"ready""#, options: .regularExpression) != nil }
        if ready { return .ready(version: version) }
        let allNotReady = outputs.allSatisfy { $0?.text.contains("not_ready") == true || $0?.text.contains("credentials_not_configured") == true }
        return allNotReady ? .notSignedIn(version: version) : .unknown(version: version)
    }

    private static func stripANSI(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{1B}\\[[0-9;]*[A-Za-z]", with: "", options: .regularExpression)
    }
}
