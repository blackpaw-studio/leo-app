import Foundation

/// Captured `git` / `rg` output under `Tests/LeoKitTests/Fixtures`. Tests parameterize over
/// every captured version directory, so adding a directory adds coverage.
enum LeoGitFixtures {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures", isDirectory: true)

    static func versions(tool: String = "git") -> [String] {
        let dir = root.appendingPathComponent(tool, isDirectory: true)
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return entries.filter { name in
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path, isDirectory: &isDirectory)
            return isDirectory.boolValue
        }.sorted()
    }

    /// The raw bytes of `<scenario>.<command>.out` for one captured version.
    static func data(_ version: String, _ name: String, tool: String = "git") throws -> Data {
        try Data(contentsOf: root.appendingPathComponent("\(tool)/\(version)/\(name).out"))
    }
}
