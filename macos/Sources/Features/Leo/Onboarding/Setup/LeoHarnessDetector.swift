import Foundation

// TODO(merge): these three types are the app-local stand-ins for the LeoKit
// equivalents (LeoHarness, LeoHarnessStatus). Swap them there; keep this file
// otherwise unchanged.

/// The coding-agent CLIs Leo can drive. `rawValue` is the harness name in config.
enum LeoHarnessID: String, CaseIterable, Sendable {
    case claude, codex, opencode, pi, antigravity

    /// The executable name; Antigravity ships as `agy`.
    var binary: String { self == .antigravity ? "agy" : rawValue }
}

enum LeoHarnessStatus: Equatable, Sendable {
    case ready(String)
    case notSignedIn(String)
    case notInstalled
    /// Installed, but the auth state can't be probed (or the probe failed).
    case unknown(String?)
}

/// Probes each harness CLI for install state, version and sign-in state.
/// Probes only read; nothing here logs a CLI in or out.
struct LeoHarnessDetector: Sendable {
    static let probeTimeout: TimeInterval = 5
    static let piProviders = ["anthropic", "openai", "google", "openai-codex"]

    let runner: any LeoProcessRunning
    /// Maps a binary name to an absolute path, nil when not installed.
    let resolve: @Sendable (String) async -> String?

    func detectAll() async -> [LeoHarnessID: LeoHarnessStatus] {
        await withTaskGroup(of: (LeoHarnessID, LeoHarnessStatus).self) { group in
            for id in LeoHarnessID.allCases { group.addTask { (id, await status(of: id)) } }
            var result: [LeoHarnessID: LeoHarnessStatus] = [:]
            for await (id, status) in group { result[id] = status }
            return result
        }
    }

    func status(of id: LeoHarnessID) async -> LeoHarnessStatus {
        guard let path = await resolve(id.binary) else { return .notInstalled }
        let version = await probeVersion(path)
        switch id {
        case .claude: return await auth(version, path, ["auth", "status"], Self.claude)
        case .codex: return await auth(version, path, ["login", "status"], Self.codex)
        case .opencode: return await opencode(version, path)
        case .pi: return await pi(version, path)
        case .antigravity: return .unknown(version)
        }
    }

    // MARK: probes

    private struct Output { let status: Int32; let text: String }

    private func run(_ path: String, _ args: [String]) async -> Output? {
        guard let r = try? await runner.run(executable: path, arguments: args, timeout: Self.probeTimeout) else { return nil }
        let text = String(decoding: r.stdout, as: UTF8.self) + "\n" + String(decoding: r.stderr, as: UTF8.self)
        return Output(status: r.status, text: Self.stripANSI(text))
    }

    private func probeVersion(_ path: String) async -> String? {
        guard let out = await run(path, ["--version"]), out.status == 0 else { return nil }
        let line = out.text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        if let range = line.range(of: #"\d+(\.\d+)+"#, options: .regularExpression) { return String(line[range]) }
        return line.isEmpty ? nil : line
    }

    private func auth(_ version: String?, _ path: String, _ args: [String], _ parse: (Output) -> Bool?) async -> LeoHarnessStatus {
        guard let out = await run(path, args), let signedIn = parse(out) else { return .unknown(version) }
        return signedIn ? .ready(version ?? "") : .notSignedIn(version ?? "")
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

    private func opencode(_ version: String?, _ path: String) async -> LeoHarnessStatus {
        guard let out = await run("/usr/bin/env", ["NO_COLOR=1", path, "auth", "list"]) else { return .unknown(version) }
        // `env` is the executable here; the fake keys on the arguments after it.
        guard out.status == 0,
              let m = out.text.range(of: #"(\d+)\s+credentials?"#, options: .regularExpression),
              let n = Int(out.text[m].prefix(while: \.isNumber))
        else { return .unknown(version) }
        return n > 0 ? .ready(version ?? "") : .notSignedIn(version ?? "")
    }

    private func pi(_ version: String?, _ path: String) async -> LeoHarnessStatus {
        let outputs = await withTaskGroup(of: Output?.self) { group in
            for p in Self.piProviders {
                group.addTask { await run(path, ["auth", "check", "--provider", p, "--no-refresh", "--json"]) }
            }
            var all: [Output?] = []
            for await o in group { all.append(o) }
            return all
        }
        let ready = outputs.contains { $0?.text.range(of: #""(status|state)"\s*:\s*"ready""#, options: .regularExpression) != nil }
        if ready { return .ready(version ?? "") }
        let allNotReady = outputs.allSatisfy { $0?.text.contains("not_ready") == true || $0?.text.contains("credentials_not_configured") == true }
        return allNotReady ? .notSignedIn(version ?? "") : .unknown(version)
    }

    private static func stripANSI(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{1B}\\[[0-9;]*[A-Za-z]", with: "", options: .regularExpression)
    }
}
