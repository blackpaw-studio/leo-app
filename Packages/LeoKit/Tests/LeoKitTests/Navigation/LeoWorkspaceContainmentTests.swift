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

    /// A byte-exact filesystem (Linux over SFTP) can hold `é` precomposed and `é` decomposed side
    /// by side. Swift `String` equality calls them equal; containment must not, or a regular file
    /// masks a symlink sibling that leads outside.
    @Test
    func namesDifferingOnlyInUnicodeNormalizationAreDistinctEntries() async throws {
        let nfc = "\u{E9}"
        let nfd = "e\u{301}"
        // Pairs, not a dictionary literal: `String` keys would collide.
        let access = ByteExactTree([
            ("/ws", [Self.entry(nfc, .file), Self.entry(nfd, .symlink), Self.entry("d" + nfc, .directory), Self.entry("d" + nfd, .directory)]),
            ("/ws/d" + nfc, [Self.entry("x", .file)]),
            ("/ws/d" + nfd, [Self.entry("x", .symlink)]),
        ])
        let check = LeoWorkspaceContainment(root: "/ws", access: access)

        #expect(Self.bytes(try await check.check(nfc)) == Array(("/ws/" + nfc).utf8))
        #expect(try await check.check(nfd) == .outside)
        #expect(Self.bytes(try await check.check("d" + nfc + "/x")) == Array(("/ws/d" + nfc + "/x").utf8))
        #expect(try await check.check("d" + nfd + "/x") == .outside)
    }

    /// A contained path's exact bytes (`String` equality would accept either normalization).
    private static func bytes(_ result: LeoWorkspaceContainmentResult) -> [UInt8]? {
        guard case .contained(let path) = result else { return nil }
        return Array(path.utf8)
    }

    private static func entry(_ name: String, _ kind: LeoFileKind) -> LeoFileEntry {
        LeoFileEntry(name: name, kind: kind, size: 1, modified: .distantPast)
    }
}

/// Folders listed by their exact UTF-8 bytes, as a Linux SFTP server would: something APFS can't hold.
private struct ByteExactTree: LeoFileAccess {
    let folders: [[UInt8]: [LeoFileEntry]]

    init(_ folders: [(String, [LeoFileEntry])]) {
        self.folders = Dictionary(uniqueKeysWithValues: folders.map { (Array($0.0.utf8), $0.1) })
    }

    func list(_ path: String) async throws -> [LeoFileEntry] {
        guard let entries = folders[Array(path.utf8)] else { throw LeoFileAccessError.notFound(path: path) }
        return entries
    }

    func stat(_ path: String) async throws -> LeoFileStat { throw LeoFileAccessError.notFound(path: path) }
    func homeDirectory() async throws -> String { "/home" }
    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents { throw LeoFileAccessError.notFound(path: path) }
    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        throw LeoFileAccessError.unavailable(reason: "read only")
    }
    func remove(_ path: String) async throws {}
    func close() async {}
}
