import Foundation
import Testing

@testable import LeoKit

/// Paths from rg or git output name files inside the workspace, or nothing: Replace All writes
/// only there.
struct LeoWorkspaceContainmentTests {
    @Test(arguments: [
        ("a.swift", "/ws/a.swift"),
        ("src/a.swift", "/ws/src/a.swift"),
        ("./src//a.swift", "/ws/src/a.swift"),
        ("~/a.swift", "/ws/~/a.swift"),
        ("..a/b", "/ws/..a/b"),
    ])
    func relativePathsResolveInsideTheRoot(relative: String, expected: String) {
        #expect(LeoWorkspaceContainment.resolve(relative, in: "/ws") == expected)
        #expect(LeoWorkspaceContainment.resolve(relative, in: "/ws/") == expected)
    }

    @Test(arguments: ["", ".", "./", "/etc/passwd", "../outside", "src/../../outside", "src/..", "a\u{0}b"])
    func pathsThatLeaveOrNameNoFileAreRefused(relative: String) {
        #expect(LeoWorkspaceContainment.resolve(relative, in: "/ws") == nil)
    }

    @Test
    func aSymlinkAnywhereBelowTheRootIsRefused() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("leo-wsp-\(UUID().uuidString.prefix(8))")
        let manager = FileManager.default
        defer { try? manager.removeItem(at: base) }
        let root = base.appendingPathComponent("ws").path
        let outside = base.appendingPathComponent("outside").path
        try manager.createDirectory(atPath: root + "/src", withIntermediateDirectories: true)
        try manager.createDirectory(atPath: outside, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: URL(fileURLWithPath: outside + "/secret.txt"))
        try Data("x".utf8).write(to: URL(fileURLWithPath: root + "/src/a.swift"))
        try manager.createSymbolicLink(atPath: root + "/link", withDestinationPath: outside)
        try manager.createSymbolicLink(atPath: root + "/src/file.swift", withDestinationPath: outside + "/secret.txt")
        let access = LeoFileAccessor.local()
        let check = LeoWorkspaceContainment(root: root, access: access)

        #expect(try await check.check("src/a.swift") == .contained(root + "/src/a.swift"))
        #expect(try await check.check("link/secret.txt") == .outside)
        #expect(try await check.check("src/file.swift") == .outside)
        #expect(try await check.check("../outside/secret.txt") == .outside)
        #expect(try await check.check(outside + "/secret.txt") == .outside)
        #expect(try await check.check("src/gone.swift") == .missing)
        #expect(try await check.check("src") == .notAFile)
        await access.close()
    }
}
