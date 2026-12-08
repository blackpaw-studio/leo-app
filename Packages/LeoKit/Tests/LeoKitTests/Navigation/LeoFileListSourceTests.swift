import Foundation
import Testing

@testable import LeoKit

/// A file tree that answers `list` and `stat`; symlinks resolve through `links`.
private actor TreeFiles: LeoFileAccess {
    var dirs: [String: [LeoFileEntry]] = [:]
    var links: [String: LeoFileKind] = [:]
    var unreadable: Set<String> = []
    private(set) var listed: [String] = []

    func add(_ dir: String, _ name: String, _ kind: LeoFileKind = .file) {
        dirs[dir, default: []].append(LeoFileEntry(name: name, kind: kind, size: 1, modified: .distantPast))
    }

    func makeUnreadable(_ path: String) { unreadable.insert(path) }

    func link(_ path: String, to kind: LeoFileKind) { links[path] = kind }

    func list(_ path: String) async throws -> [LeoFileEntry] {
        listed.append(path)
        if unreadable.contains(path) { throw LeoFileAccessError.unavailable(reason: "permission denied") }
        return dirs[path] ?? []
    }

    func stat(_ path: String) async throws -> LeoFileStat {
        guard let kind = links[path] else { throw LeoFileAccessError.notFound(path: path) }
        return LeoFileStat(kind: kind, size: 1, modified: .distantPast, permissions: 0o644)
    }

    func homeDirectory() async throws -> String { "/home" }
    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents { throw LeoFileAccessError.notFound(path: path) }
    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        throw LeoFileAccessError.unavailable(reason: "read only")
    }
    func create(at path: String, from source: any LeoFileByteSource, staging: String) async throws -> LeoFileStat {
        throw LeoFileAccessError.unavailable(reason: "read only")
    }
    func remove(_ path: String) async throws {}
    func close() async {}
}

@Suite struct LeoFileListSourceTests {
    private static func workspace(_ runner: LeoFakeCommandRunner) -> LeoGitWorkspace {
        LeoGitWorkspace(runner: runner, directory: "/repo/sub", versionCache: LeoGitVersionCache(), sleep: { _ in })
    }

    private static let notARepo = LeoCommandResult.ok(status: 128, stderr: "fatal: not a git repository")

    @Test func repoUsesGit() async throws {
        let fake = LeoGitWorkspaceTests.host(["ls-files": .ok("a.swift\u{0}b/c.swift\u{0}")])
        let loaded = try await LeoFileListSource.load(workspace: Self.workspace(fake), files: TreeFiles())
        #expect(loaded.origin == .git)
        #expect(loaded.list.paths == ["a.swift", "b/c.swift"])
        #expect(loaded.origin.supportsModifiedTags)
        let ls = try #require(await fake.commands.last { $0.kind == "ls-files" })
        #expect(ls.directory == "/repo/sub", "a repo listing is scoped to the workspace folder")
    }

    @Test func nonRepoUsesRg() async throws {
        let fake = LeoGitWorkspaceTests.host(["rev-parse": Self.notARepo, "rg": .ok("x.txt\u{0}")])
        let loaded = try await LeoFileListSource.load(workspace: Self.workspace(fake), files: TreeFiles())
        #expect(loaded.origin == .ripgrep)
        #expect(loaded.list.paths == ["x.txt"])
        #expect(!loaded.origin.supportsModifiedTags)
    }

    @Test func noRgFallsBackToWalk() async throws {
        let fake = LeoGitWorkspaceTests.host(["rev-parse": Self.notARepo])
        let files = TreeFiles()
        await files.add("/repo/sub", "a.txt")
        await files.add("/repo/sub", "dir", .directory)
        await files.add("/repo/sub/dir", "b.txt")
        let missing = LeoFakeCommandRunner { command throws(LeoCommandError) in
            if command.argv.first == "rg" { throw .toolMissing("rg") }
            return try await fake.run(command)
        }
        let loaded = try await LeoFileListSource.load(workspace: Self.workspace(missing), files: files)
        #expect(loaded.origin == .walk)
        #expect(loaded.list.paths == ["a.txt", "dir/b.txt"])
        #expect(!loaded.origin.supportsModifiedTags)
    }

    @Test func walkSkipsHeavyDirsAndCapsAt20000() async throws {
        let files = TreeFiles()
        for name in [".git", "node_modules", ".build", "DerivedData", "src"] { await files.add("/w", name, .directory) }
        for name in [".git", "node_modules", ".build", "DerivedData"] { await files.add("/w/\(name)", "skipped.txt") }
        await files.add("/w/src", "kept.swift")
        let walked = try await LeoFileTreeWalker(files: files).walk(root: "/w")
        #expect(walked.paths == ["src/kept.swift"])
        #expect(!walked.isTruncated)
        let listed = await files.listed
        #expect(!listed.contains { $0.contains("node_modules") || $0.contains(".git") }, "skipped directories are never listed")

        let big = TreeFiles()
        for index in 0..<(LeoFileTreeWalker.entryLimit + 5) { await big.add("/w", "f\(index)") }
        let capped = try await LeoFileTreeWalker(files: big).walk(root: "/w")
        #expect(capped.paths.count == LeoFileTreeWalker.entryLimit)
        #expect(capped.isTruncated)
    }

    @Test func walkNeverFollowsSymlinkedDirectories() async throws {
        let files = TreeFiles()
        await files.add("/w", "loop", .symlink)
        await files.link("/w/loop", to: .directory)
        await files.add("/w", "alias.txt", .symlink)
        await files.link("/w/alias.txt", to: .file)
        await files.add("/w", "dangling", .symlink)
        await files.add("/w/loop", "inside.txt")
        let walked = try await LeoFileTreeWalker(files: files).walk(root: "/w")
        #expect(walked.paths == ["alias.txt"])
        #expect(!(await files.listed).contains("/w/loop"))
    }

    @Test func walkSkipsAnUnreadableSubdirectoryButNotTheRoot() async throws {
        let files = TreeFiles()
        await files.add("/w", "a.txt")
        await files.add("/w", "locked", .directory)
        await files.add("/w", "open", .directory)
        await files.add("/w/locked", "secret.txt")
        await files.add("/w/open", "b.txt")
        await files.makeUnreadable("/w/locked")
        let walked = try await LeoFileTreeWalker(files: files).walk(root: "/w")
        #expect(Set(walked.paths) == ["a.txt", "open/b.txt"])

        await files.makeUnreadable("/w")
        await #expect(throws: (any Error).self) { try await LeoFileTreeWalker(files: files).walk(root: "/w") }
    }

    @Test func capAt200000SetsTruncated() async throws {
        let big = (0..<(LeoGitWorkspace.fileLimit + 5)).map { "f\($0)" }.joined(separator: "\u{0}")
        let fake = LeoGitWorkspaceTests.host(["ls-files": .ok(big)])
        let loaded = try await LeoFileListSource.load(workspace: Self.workspace(fake), files: TreeFiles())
        #expect(loaded.list.paths.count == LeoGitWorkspace.fileLimit)
        #expect(loaded.list.isTruncated)
    }
}
