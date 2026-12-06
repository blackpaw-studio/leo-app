import Foundation
import LeoKit

/// `LeoHeadBlobSource` over `LeoGitWorkspace`: the row's agent workspace is the only repo
/// (decision 8), so a file outside it, or a row with no workspace, gets no bars.
@MainActor
final class LeoGitHeadBlobSource: LeoHeadBlobSource {
    /// The row's agent workspace, read when asked (the browser's root moves with the agent).
    typealias Scope = @MainActor () -> (host: LeoHostID, directory: String)?
    typealias MakeWorkspace = @MainActor (LeoHostID, String) -> LeoGitWorkspace?

    private let scope: Scope
    private let makeWorkspace: MakeWorkspace
    private var workspaces: [String: LeoGitWorkspace] = [:]

    init(scope: @escaping Scope, makeWorkspace: @escaping MakeWorkspace) {
        self.scope = scope
        self.makeWorkspace = makeWorkspace
    }

    func head(for file: LeoEditorFileID) async -> LeoHeadBlob {
        guard let scope = scope(), scope.host == file.host, Self.contains(file.path, in: scope.directory) else { return .unavailable }
        // No workspace means no runner right now (the machine is disconnected): not a verdict.
        guard let workspace = workspace(host: scope.host, directory: scope.directory) else { return .failed }
        do {
            guard case .repository(let root) = try await workspace.repository() else { return .unavailable }
            guard let relative = Self.relativePath(of: file.path, root: root, isLocal: file.host == .local) else { return .unavailable }
            guard let data = try await headBlob(of: relative, in: workspace) else { return .untracked }
            guard let text = String(data: data, encoding: .utf8) else { return .unavailable }
            return .text(text)
        } catch {
            if case .command = error {
                // The runner may be bound to a connection that is gone; build a fresh one next time.
                workspaces[Self.key(host: scope.host, directory: scope.directory)] = nil
                return .failed
            }
            return .unavailable
        }
    }

    /// The file's bytes at HEAD; nil when HEAD doesn't have it, which includes a repository with no
    /// commit yet (HEAD doesn't resolve: git fails with 128, and nothing is tracked).
    private func headBlob(of path: String, in workspace: LeoGitWorkspace) async throws(LeoGitError) -> Data? {
        do { return try await workspace.blob(rev: "HEAD", path: path) } catch {
            guard case .failed(status: 128, _) = error, try await workspace.status().branch.oid == .initial else { throw error }
            return nil
        }
    }

    /// The checked-out branch of the row's workspace (nil when detached or not a repository).
    func branch(for file: LeoEditorFileID) async -> String? {
        guard let scope = scope(), scope.host == file.host, Self.contains(file.path, in: scope.directory),
              let workspace = workspace(host: scope.host, directory: scope.directory),
              let name = try? await workspace.currentBranch() else { return nil }
        return name
    }

    private func workspace(host: LeoHostID, directory: String) -> LeoGitWorkspace? {
        let key = Self.key(host: host, directory: directory)
        if let existing = workspaces[key] { return existing }
        guard let made = makeWorkspace(host, directory) else { return nil }
        workspaces[key] = made
        return made
    }

    private static func key(host: LeoHostID, directory: String) -> String {
        "\(host.displayName)\u{0}\(directory)"
    }

    static func contains(_ path: String, in directory: String) -> Bool {
        let prefix = directory.hasSuffix("/") ? directory : directory + "/"
        return path.hasPrefix(prefix)
    }

    /// `path` relative to the repository root. git reports the root with symlinks resolved
    /// (/tmp → /private/tmp), so a local path that doesn't match is resolved the same way.
    static func relativePath(of path: String, root: String, isLocal: Bool) -> String? {
        let prefix = root.hasSuffix("/") ? root : root + "/"
        if path.hasPrefix(prefix) { return String(path.dropFirst(prefix.count)) }
        guard isLocal else { return nil }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return resolved.hasPrefix(prefix) ? String(resolved.dropFirst(prefix.count)) : nil
    }
}
