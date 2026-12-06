import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Records every command it runs, then runs it for real.
private final class LeoRecordingCommandRunner: LeoCommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[String]] = []
    private let base = LeoLocalCommandRunner()

    var argvs: [[String]] { lock.withLock { recorded } }

    func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
        lock.withLock { recorded.append(command.argv) }
        return try await base.run(command)
    }
}

/// Acceptance criterion 1: the bars match `git diff -U0 HEAD`, on a real repository, with
/// edits made on disk.
@MainActor
struct LeoChangeBarsGitIntegrationTests {
    private func git(_ args: [String], in directory: String) async throws -> String {
        let runner = LeoLocalCommandRunner()
        let result = try await runner.run(LeoExecTestSupport.command(["git"] + args, directory: directory))
        #expect(result.status == 0, "git \(args) failed: \(result.stderr)")
        return String(bytes: result.stdout, encoding: .utf8) ?? ""
    }

    /// The first non-empty bars `model` publishes for `file` after `start` runs (subscribed first,
    /// so none is missed). Real git decides how long that takes, so the only deadline is a hang
    /// guard; an empty result means it passed.
    private func firstBars(of model: LeoChangeBarsModel, for file: LeoEditorFileID, after start: () -> Void) async -> [LeoLineChange] {
        var subscription: AnyCancellable?
        let changes = await withCheckedContinuation { (continuation: CheckedContinuation<[LeoLineChange], Never>) in
            subscription = model.updates
                .first { $0.file == file && !$0.changes.isEmpty }
                .map(\.changes)
                .timeout(.seconds(LeoExecTestSupport.hangGuard), scheduler: DispatchQueue.main)
                .replaceEmpty(with: [])
                .sink { continuation.resume(returning: $0) }
            start()
        }
        subscription?.cancel()
        return changes
    }

    /// The bars `git diff -U0` implies for each hunk header.
    private func expectedChanges(fromDiff diff: String) -> [LeoLineChange] {
        var result: [LeoLineChange] = []
        for line in diff.split(separator: "\n") where line.hasPrefix("@@") {
            let parts = line.split(separator: " ")  // @@ -a,b +c,d @@
            func range(_ token: Substring) -> (start: Int, count: Int) {
                let fields = token.dropFirst().split(separator: ",")
                return (Int(fields[0]) ?? 0, fields.count > 1 ? Int(fields[1]) ?? 0 : 1)
            }
            let old = range(parts[1]), new = range(parts[2])
            let start = new.count > 0 ? new.start - 1 : new.start
            let paired = min(old.count, new.count)
            if paired > 0 { result.append(.modified(lines: start..<(start + paired))) }
            if new.count > paired { result.append(.added(lines: (start + paired)..<(start + new.count))) }
            if old.count > paired { result.append(.deleted(afterLine: start + paired - 1)) }
        }
        return result
    }

    @Test func barsMatchGitDiffHEAD() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let root = LeoExecTestSupport.realPath(directory)
        _ = try await git(["init", "-q"], in: root)
        _ = try await git(["config", "user.email", "t@example.com"], in: root)
        _ = try await git(["config", "user.name", "T"], in: root)
        let path = root + "/a.swift"
        let original = (1...14).map { "let value\($0) = \($0)" }
        try original.joined(separator: "\n").appending("\n").write(toFile: path, atomically: true, encoding: .utf8)
        _ = try await git(["add", "a.swift"], in: root)
        _ = try await git(["commit", "-q", "-m", "init"], in: root)

        var edited = original
        edited[2] = "let value3 = 333"
        edited.insert(contentsOf: ["let extraA = 1", "let extraB = 2"], at: 7)
        edited.remove(at: 13)
        try edited.joined(separator: "\n").appending("\n").write(toFile: path, atomically: true, encoding: .utf8)

        let workspace = LeoGitWorkspace(runner: LeoLocalCommandRunner(), directory: root, versionCache: LeoGitVersionCache(), sleep: { _ in })
        let source = LeoGitHeadBlobSource(scope: { (.local, root) }, makeWorkspace: { _, _ in workspace })
        let file = LeoEditorFileID(host: .local, path: path)
        let model = LeoChangeBarsModel(source: source)
        let changes = await firstBars(of: model, for: file) {
            model.open(file) { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }
        }

        let diff = try await git(["diff", "-U0", "HEAD"], in: root)
        let expected = expectedChanges(fromDiff: diff)
        #expect(!expected.isEmpty)
        #expect(changes == expected)
    }

    @Test func untrackedFileInARepositoryIsAllAdded() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let root = LeoExecTestSupport.realPath(directory)
        _ = try await git(["init", "-q"], in: root)
        let path = root + "/new.swift"
        try "a\nb\n".write(toFile: path, atomically: true, encoding: .utf8)
        let workspace = LeoGitWorkspace(runner: LeoLocalCommandRunner(), directory: root, versionCache: LeoGitVersionCache(), sleep: { _ in })
        let source = LeoGitHeadBlobSource(scope: { (.local, root) }, makeWorkspace: { _, _ in workspace })
        #expect(await source.head(for: LeoEditorFileID(host: .local, path: path)) == .untracked)
    }

    @Test func aFileOutsideTheWorkspaceHasNoBars() async throws {
        let source = LeoGitHeadBlobSource(scope: { (.local, "/repo") }, makeWorkspace: { _, _ in nil })
        #expect(await source.head(for: LeoEditorFileID(host: .local, path: "/elsewhere/a.swift")) == .unavailable)
        let none = LeoGitHeadBlobSource(scope: { nil }, makeWorkspace: { _, _ in nil })
        #expect(await none.head(for: LeoEditorFileID(host: .local, path: "/repo/a.swift")) == .unavailable)
    }

    @Test func theBranchQueryDoesNotRunStatus() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let root = LeoExecTestSupport.realPath(directory)
        _ = try await git(["init", "-q", "-b", "gate-fixes"], in: root)
        try "a\n".write(toFile: root + "/untracked.swift", atomically: true, encoding: .utf8)
        let runner = LeoRecordingCommandRunner()
        let workspace = LeoGitWorkspace(runner: runner, directory: root, versionCache: LeoGitVersionCache(), sleep: { _ in })
        let source = LeoGitHeadBlobSource(scope: { (.local, root) }, makeWorkspace: { _, _ in workspace })

        let branch = await source.branch(for: LeoEditorFileID(host: .local, path: root + "/untracked.swift"))

        #expect(branch == "gate-fixes")
        #expect(!runner.argvs.contains { $0.contains("status") }, "status walks the tree for untracked files")
    }
}
