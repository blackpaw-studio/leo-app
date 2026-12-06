#if DEBUG
import Foundation
import OSLog
import LeoKit

/// DEBUG builds only: opens the local file named by `LEO_OPEN_FILE` (an
/// absolute path) in the first window's editor pane once that window is up,
/// so GUI checks of the editor needn't get past the Open File panel. The
/// path is taken literally (no `:line:column`) and read on this Mac
/// whatever host is selected. Relative, empty or missing paths are logged
/// and ignored.
@MainActor final class LeoOpenFileFixture {
    static let environmentKey = "LEO_OPEN_FILE"
    /// A second file, opened to the side of the first (a second editor group).
    static let sideEnvironmentKey = "LEO_OPEN_FILE_SIDE"
    /// The folder git runs in for a fixture file, as if an agent's workspace were open there.
    static let workspaceEnvironmentKey = "LEO_OPEN_FILE_REPO"
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    /// Cleared once the first window has opened it.
    private var pending: String?

    init(path: String? = LeoOpenFileFixture.path()) {
        pending = path
    }

    nonisolated static func path(
        key: String = environmentKey,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        isFile: (String) -> Bool = LeoOpenFileFixture.isRegularFile
    ) -> String? {
        guard let path = environment[key] else { return nil }
        guard path.hasPrefix("/") else {
            logger.error("\(key, privacy: .public) ignored: \"\(path, privacy: .public)\" is not an absolute path")
            return nil
        }
        guard isFile(path) else {
            logger.error("\(key, privacy: .public) ignored: \(path, privacy: .public) is not a file")
            return nil
        }
        return path
    }

    /// The fixture's workspace folder, when `LEO_OPEN_FILE_REPO` names an absolute one.
    nonisolated static func workspace(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        environment[workspaceEnvironmentKey].flatMap { $0.hasPrefix("/") ? $0 : nil }
    }

    nonisolated static func isRegularFile(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }

    /// A window's session is up: the first one hands the path to `open`.
    func windowCameUp(open: (String) -> Void) {
        guard let path = pending else { return }
        pending = nil
        open(path)
    }
}

extension LeoRuntime {
    /// Opens `path` in `session`'s editor with local file access, not the
    /// window's (which refuses local files while a remote host is selected).
    func openFixtureFile(_ path: String, in session: LeoWindowSession, reportError: (Error) -> Void) async {
        let access: @MainActor (LeoHostID) throws -> any LeoFileAccess = { _ in LeoSlowSaveFixture.wrapIfSet(LeoFileAccessor.local()) }
        do {
            try await session.editor.open(LeoEditorFileID(host: .local, path: path), access: access)
            if let side = LeoOpenFileFixture.path(key: LeoOpenFileFixture.sideEnvironmentKey) {
                try await session.panes.active.openToSide(LeoEditorFileID(host: .local, path: side), access: access)
            }
        } catch {
            reportError(error)
        }
    }
}
#endif
