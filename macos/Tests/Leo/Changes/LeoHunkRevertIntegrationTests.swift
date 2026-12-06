import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Revert in a real repository: a branch with a committed edit (line 10) and
/// an uncommitted one (line 30), loaded through the row's real git source.
@MainActor
struct LeoHunkRevertIntegrationTests {
    private static let base = (1...40).map { "let value\($0) = \($0)" }

    private static func text(_ replacing: [Int: String]) -> String {
        base.enumerated().map { replacing[$0.offset + 1] ?? $0.element }.joined(separator: "\n") + "\n"
    }

    private func git(_ args: [String], in directory: String) async throws -> String {
        let result = try await LeoLocalCommandRunner().run(LeoExecTestSupport.command(["git"] + args, directory: directory))
        #expect(result.status == 0, "git \(args) failed: \(result.stderr)")
        return String(bytes: result.stdout, encoding: .utf8) ?? ""
    }

    /// A repo on `feat` off `main`: line 10 changed in a commit, line 30 changed on disk only.
    private func makeRepository() async throws -> (root: String, cleanup: () -> Void) {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        let root = LeoExecTestSupport.realPath(directory)
        _ = try await git(["init", "-q", "-b", "main"], in: root)
        _ = try await git(["config", "user.email", "t@example.com"], in: root)
        _ = try await git(["config", "user.name", "T"], in: root)
        try Self.text([:]).write(toFile: root + "/a.swift", atomically: true, encoding: .utf8)
        _ = try await git(["add", "a.swift"], in: root)
        _ = try await git(["commit", "-q", "-m", "base"], in: root)
        _ = try await git(["switch", "-q", "-c", "feat"], in: root)
        try Self.text([10: "let ten = 10"]).write(toFile: root + "/a.swift", atomically: true, encoding: .utf8)
        _ = try await git(["commit", "-q", "-am", "ten"], in: root)
        try Self.text([10: "let ten = 10", 30: "let thirty = 30"]).write(toFile: root + "/a.swift", atomically: true, encoding: .utf8)
        return (root, { try? FileManager.default.removeItem(at: directory) })
    }

    /// The diff of `a.swift` in All changes, through the row's real git source and documents.
    private func showAllChanges(root: String) async throws -> (LeoDiffViewRig, LeoEditorDocumentStore) {
        let workspace = LeoGitWorkspace(runner: LeoLocalCommandRunner(), directory: root, versionCache: LeoGitVersionCache(), sleep: { _ in })
        let source = LeoGitChangesSource(workspace: workspace, files: LeoFileAccessor.local(), onTransportFailure: {})
        let store = LeoEditorDocumentStore()
        let rig = LeoDiffViewRig(
            documents: .store(store, makeAccess: { _ in LeoFileAccessor.local() }),
            changesConfigure: { $0.source = { source } },
            configure: { $0.texts = { source } })
        await rig.changes.model.open()
        await rig.controller.load(path: "a.swift")
        rig.layOut()
        return (rig, store)
    }

    private func hunk(containingNewLine line: Int, in controller: LeoDiffViewController) throws -> Int {
        try #require(controller.hunks.firstIndex { ($0.newStart..<($0.newStart + $0.newCount)).contains(line) })
    }

    @Test func revertCommittedHunkIntoCleanFile() async throws {
        let (root, cleanup) = try await makeRepository()
        defer { cleanup() }
        let (rig, _) = try await showAllChanges(root: root)
        defer { Task { await rig.close() } }
        try #require(rig.controller.hunks.count == 2, "the committed and the uncommitted edit")

        await rig.controller.revertHunk(at: try hunk(containingNewLine: 10, in: rig.controller))
        let disk = try String(contentsOfFile: root + "/a.swift", encoding: .utf8)
        #expect(disk == Self.text([30: "let thirty = 30"]), "line 10 is main's again; line 30 untouched")
        #expect(rig.controller.revertNotice == .reverted)
        let mergeBase = try await git(["merge-base", "HEAD", "main"], in: root).trimmingCharacters(in: .whitespacesAndNewlines)
        let remaining = try await git(["diff", "-U0", mergeBase, "--", "a.swift"], in: root)
        #expect(!remaining.contains("ten") && remaining.contains("+let thirty = 30"))
    }

    @Test func revertIntoDirtyBuffer() async throws {
        let (root, cleanup) = try await makeRepository()
        defer { cleanup() }
        let (rig, _) = try await showAllChanges(root: root)
        defer { Task { await rig.close() } }
        let new = try #require(rig.controller.newSide)
        let document = try #require(rig.controller.content?.document)
        new.typeAsOneEvent("// typed\n")
        try #require(document.isDirty)

        // The uncommitted hunk goes back to HEAD, in the buffer only.
        await rig.controller.revertHunk(at: try hunk(containingNewLine: 30, in: rig.controller))
        #expect(document.buffer.text == "// typed\n" + Self.text([10: "let ten = 10"]))
        let disk = try String(contentsOfFile: root + "/a.swift", encoding: .utf8)
        #expect(disk == Self.text([10: "let ten = 10", 30: "let thirty = 30"]), "nothing saved")

        document.buffer.undoManager.undo()
        #expect(document.buffer.text == "// typed\n" + disk)
    }
}
