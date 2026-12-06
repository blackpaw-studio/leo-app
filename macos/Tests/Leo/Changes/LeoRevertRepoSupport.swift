import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A real repository for Revert: `feat` off `main`, with line 10 of `a.swift`
/// changed in a commit and line 30 changed on disk only.
@MainActor
struct LeoRevertRepo {
    static let base = (1...40).map { "let value\($0) = \($0)" }

    /// `base` with `replacing`'s lines (1-based), newline-terminated.
    static func text(_ replacing: [Int: String]) -> String {
        base.enumerated().map { replacing[$0.offset + 1] ?? $0.element }.joined(separator: "\n") + "\n"
    }

    /// What `a.swift` holds on disk after `make()`.
    static let worktree = text([10: "let ten = 10", 30: "let thirty = 30"])

    let root: String
    private let directory: URL

    static func make() async throws -> LeoRevertRepo {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        let repo = LeoRevertRepo(root: LeoExecTestSupport.realPath(directory), directory: directory)
        _ = try await repo.git(["init", "-q", "-b", "main"])
        _ = try await repo.git(["config", "user.email", "t@example.com"])
        _ = try await repo.git(["config", "user.name", "T"])
        try repo.write(text([:]), to: "a.swift")
        _ = try await repo.git(["add", "a.swift"])
        _ = try await repo.git(["commit", "-q", "-m", "base"])
        _ = try await repo.git(["switch", "-q", "-c", "feat"])
        try repo.write(text([10: "let ten = 10"]), to: "a.swift")
        _ = try await repo.git(["commit", "-q", "-am", "ten"])
        try repo.write(worktree, to: "a.swift")
        return repo
    }

    @discardableResult
    func git(_ args: [String]) async throws -> String {
        let result = try await LeoLocalCommandRunner().run(LeoExecTestSupport.command(["git"] + args, directory: root))
        #expect(result.status == 0, "git \(args) failed: \(result.stderr)")
        return String(bytes: result.stdout, encoding: .utf8) ?? ""
    }

    func read(_ name: String) throws -> String {
        try String(contentsOfFile: root + "/" + name, encoding: .utf8)
    }

    func write(_ text: String, to name: String) throws {
        try text.write(toFile: root + "/" + name, atomically: true, encoding: .utf8)
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The diff of `path` in `scope`, through the row's real git source and
    /// documents; `texts` wraps the source the diff reads versions from.
    func show(
        _ path: String = "a.swift", scope: LeoDiffScope = .allChanges,
        texts: (LeoGitChangesSource) -> any LeoDiffTextSource = { $0 }
    ) async -> LeoDiffViewRig {
        let workspace = LeoGitWorkspace(
            runner: LeoLocalCommandRunner(), directory: root, versionCache: LeoGitVersionCache(), files: LeoFileAccessor.local(), sleep: { _ in })
        let source = LeoGitChangesSource(workspace: workspace, files: LeoFileAccessor.local(), onTransportFailure: {})
        let diffTexts = texts(source)
        let rig = LeoDiffViewRig(
            documents: .store(LeoEditorDocumentStore(), makeAccess: { _ in LeoFileAccessor.local() }),
            changesConfigure: { $0.source = { source } },
            configure: { $0.texts = { diffTexts } })
        await rig.changes.model.open()
        if scope != .allChanges { await rig.changes.model.setScope(scope) }
        await rig.controller.load(path: path)
        rig.layOut()
        return rig
    }

    /// The index of the hunk whose new side covers `line`.
    static func hunk(containingNewLine line: Int, in controller: LeoDiffViewController) throws -> Int {
        try #require(controller.hunks.firstIndex { ($0.newStart..<($0.newStart + $0.newCount)).contains(line) })
    }
}
