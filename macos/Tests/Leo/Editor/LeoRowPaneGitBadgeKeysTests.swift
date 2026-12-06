import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Files outline's git badges are keyed by the paths the outline itself shows: the browser's root
/// plus the file's place under it, whether that root is a symlink or a folder inside the repository.
/// Real git, a real symlink and a real subfolder; git answers with the resolved path.
@MainActor
struct LeoRowPaneGitBadgeKeysTests {
    private struct Layout {
        let base: URL
        /// The repository, at its resolved path.
        let repo: String
        /// A symlink to the repository, under the unresolved temporary path.
        let link: String
    }

    private func git(_ args: [String], in directory: String) async throws {
        let result = try await LeoLocalCommandRunner().run(LeoExecTestSupport.command(["git"] + args, directory: directory))
        #expect(result.status == 0, "git \(args) failed: \(result.stderr)")
    }

    /// A repository with `a.txt` committed then edited, an untracked `b.txt`, and `sub/c.txt` edited.
    private func makeLayout() async throws -> Layout {
        let base = try LeoExecTestSupport.temporaryDirectory()
        let repo = LeoExecTestSupport.realPath(base) + "/repo"
        try FileManager.default.createDirectory(atPath: repo + "/sub", withIntermediateDirectories: true)
        try await git(["init", "-q"], in: repo)
        try await git(["config", "user.email", "t@example.com"], in: repo)
        try await git(["config", "user.name", "T"], in: repo)
        for file in ["a.txt", "sub/c.txt"] { try "one\n".write(toFile: repo + "/" + file, atomically: true, encoding: .utf8) }
        try await git(["add", "."], in: repo)
        try await git(["commit", "-q", "-m", "init"], in: repo)
        for file in ["a.txt", "sub/c.txt"] { try "two\n".write(toFile: repo + "/" + file, atomically: true, encoding: .utf8) }
        try "new\n".write(toFile: repo + "/b.txt", atomically: true, encoding: .utf8)
        let link = base.path + "/link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: repo)
        return Layout(base: base, repo: repo, link: link)
    }

    /// A row whose browser is open on `workspace` and whose Changes model reads it with real git.
    private func openedPane(at workspace: String) async -> LeoRowPane {
        let git = LeoGitWorkspace(
            runner: LeoLocalCommandRunner(), directory: workspace, versionCache: LeoGitVersionCache(), files: LeoFileAccessor.local(),
            sleep: { _ in })
        let source = LeoGitChangesSource(workspace: git, files: LeoFileAccessor.local(), onTransportFailure: {})
        let rig = LeoChangesRig(LeoFakeChangesSource(), configure: { $0.source = { source } })
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
        pane.changes = rig.model
        await pane.browser.open(LeoEditorAgentContext(host: .local, name: "alfred", workspace: workspace))
        await rig.model.open()
        withExtendedLifetime(rig) {}
        return pane
    }

    @Test func aSymlinkedWorkspaceGetsItsBadges() async throws {
        let layout = try await makeLayout()
        defer { try? FileManager.default.removeItem(at: layout.base) }

        let pane = await openedPane(at: layout.link)

        #expect(pane.browser.badge(forFile: layout.link + "/a.txt") == .modified)
        #expect(pane.browser.badge(forFile: layout.link + "/b.txt") == .untracked)
        #expect(pane.browser.hasChanges(inFolder: layout.link + "/sub"))
        await pane.release()
    }

    @Test func aWorkspaceInsideTheRepositoryKeysByItsOwnRoot() async throws {
        let layout = try await makeLayout()
        defer { try? FileManager.default.removeItem(at: layout.base) }

        let pane = await openedPane(at: layout.link + "/sub")

        #expect(pane.browser.badge(forFile: layout.link + "/sub/c.txt") == .modified)
        #expect(pane.browser.badge(forFile: layout.link + "/a.txt") == nil, "outside the browser's root")
        await pane.release()
    }
}
