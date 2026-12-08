import Foundation

/// Which mechanism produced a file list.
public enum LeoFileListOrigin: Sendable, Equatable {
    case git
    case ripgrep
    case walk

    /// Only git knows which files are modified, so the Modified tags need it.
    public var supportsModifiedTags: Bool { self == .git }
}

public struct LeoLoadedFileList: Sendable, Equatable {
    public let list: LeoFileList
    public let origin: LeoFileListOrigin
}

/// Quick Open's file list: git in a repository, ripgrep otherwise, and an SFTP walk on a host
/// without ripgrep.
public enum LeoFileListSource {
    /// Throws what git or the file access threw; only a missing `rg` falls through to the walk.
    public static func load(workspace: LeoGitWorkspace, files: any LeoFileAccess) async throws -> LeoLoadedFileList {
        let isRepository: Bool
        if case .repository = try await workspace.repository() { isRepository = true } else { isRepository = false }
        do {
            let list = try await workspace.listFiles(scope: .workspace)
            return LeoLoadedFileList(list: list, origin: isRepository ? .git : .ripgrep)
        } catch .command(.toolMissing("rg")) {
            let list = try await LeoFileTreeWalker(files: files).walk(root: workspace.directory)
            return LeoLoadedFileList(list: list, origin: .walk)
        }
    }
}
