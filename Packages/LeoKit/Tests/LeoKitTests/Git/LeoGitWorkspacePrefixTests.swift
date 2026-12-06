#if os(macOS)
import Foundation
import Testing

@testable import LeoKit

/// `workspacePrefix()`: where the workspace's folder sits inside its repository, from `git rev-parse
/// --show-prefix`. Real git; it answers the same however the folder was reached (a symlink, say).
@Suite(.enabled(if: LeoTestProcessRunner.gitIsInstalled))
struct LeoGitWorkspacePrefixTests {
    private func workspace(_ repo: LeoGitWorkspaceIntegrationTests.Repo, directory: String) -> LeoGitWorkspace {
        LeoGitWorkspace(runner: repo.runner, directory: directory, versionCache: LeoGitVersionCache(), sleep: { _ in })
    }

    @Test func theTopOfTheRepositoryHasNoPrefix() async throws {
        let repo = try await LeoGitWorkspaceIntegrationTests.Repo.make()

        #expect(try await repo.workspace.workspacePrefix() == "")
    }

    @Test func aFolderInsideTheRepositoryHasItsPathWithATrailingSlash() async throws {
        let repo = try await LeoGitWorkspaceIntegrationTests.Repo.make()
        let sub = repo.root.appendingPathComponent("macos/Sources")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)

        #expect(try await workspace(repo, directory: sub.path).workspacePrefix() == "macos/Sources/")
    }

    @Test func aSymlinkedFolderHasTheSamePrefixAsItsTarget() async throws {
        let repo = try await LeoGitWorkspaceIntegrationTests.Repo.make()
        try FileManager.default.createDirectory(at: repo.root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        let link = repo.temp.url.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: repo.root)

        #expect(try await workspace(repo, directory: link.appendingPathComponent("sub").path).workspacePrefix() == "sub/")
    }
}
#endif
