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

/// One directory of `count` files, made one entry at a time: `produced` is how many a listing read.
private actor HugeDirectory: LeoFileAccess {
    let count: Int
    let nameLength: Int
    private(set) var produced = 0

    init(count: Int, nameLength: Int) {
        self.count = count
        self.nameLength = nameLength
    }

    private func entry(_ index: Int) -> LeoFileEntry {
        produced += 1
        let name = String(String(index).reversed()).padding(toLength: nameLength, withPad: "x", startingAt: 0)
        return LeoFileEntry(name: name, kind: .file, size: 1, modified: .distantPast)
    }

    func list(_ path: String) async throws -> [LeoFileEntry] {
        path == "/w" ? (0..<count).map(entry) : []
    }

    /// Reads one entry past the budget, as a real bounded listing does to learn there is more.
    func list(_ path: String, within budget: LeoListingBudget) async throws -> LeoBoundedListing {
        guard path == "/w" else { return LeoBoundedListing(entries: [], isTruncated: false) }
        var read: [LeoFileEntry] = []
        var bytes = 0
        for index in 0..<count {
            let next = entry(index)
            bytes += next.name.utf8.count
            read.append(next)
            if read.count > budget.entries || bytes > budget.nameBytes { break }
        }
        return budget.apply(to: read)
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

@Suite struct LeoFileListSourceTests {
    private static func workspace(_ runner: any LeoCommandRunner) -> LeoGitWorkspace {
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

    @Test func aWalkOverAHugeDirectoryReadsNoMoreThanItsBudget() async throws {
        let files = HugeDirectory(count: 10_000, nameLength: 8)
        let walked = try await LeoFileTreeWalker(files: files, limit: 100).walk(root: "/w")
        #expect(walked.paths.count == 100)
        #expect(walked.isTruncated)
        #expect(await files.produced <= 101, "the listing stops at the cap instead of reading the whole directory")
    }

    @Test func aWalkStopsAtItsNameByteBudget() async throws {
        let files = HugeDirectory(count: 10_000, nameLength: 100)
        let walked = try await LeoFileTreeWalker(files: files, limit: 20_000, nameByteLimit: 1_000).walk(root: "/w")
        #expect(walked.paths.count == 10)
        #expect(walked.isTruncated)
        #expect(await files.produced <= 11)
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

    // MARK: Streamed listing

    private typealias Step = LeoScriptedStreamRunner.Step

    private static func streamed(_ script: @escaping @Sendable (LeoCommand) -> [Step]) -> LeoScriptedStreamRunner {
        LeoScriptedStreamRunner { command in
            switch command.kind {
            case "version": return [.text("git version 2.45.0\n"), .exit(0)]
            case "rev-parse": return [.text("/repo\n"), .exit(0)]
            default: return script(command)
            }
        }
    }

    /// `count` NUL-terminated paths, in chunks of 1,000 (a chunk boundary can fall mid-path).
    private static func generated(_ count: Int, perChunk: Int = 1_000) -> [Step] {
        stride(from: 0, to: count, by: perChunk).map { start in
            .text((start..<min(start + perChunk, count)).map { "f\($0)\u{0}" }.joined())
        }
    }

    @Test func overCapOutputIsTruncatedAndTheProcessIsStopped() async throws {
        let runner = Self.streamed { _ in Self.generated(LeoGitWorkspace.fileLimit + 1_500) + [.hang] }
        let list = try await Self.workspace(runner).listFiles(scope: .workspace)
        #expect(list.paths.count == LeoGitWorkspace.fileLimit)
        #expect(list.paths.first == "f0" && list.paths.last == "f\(LeoGitWorkspace.fileLimit - 1)")
        #expect(list.isTruncated)
        #expect(runner.wasCancelled { $0.kind == "ls-files" }, "stopped, not drained")
    }

    @Test func exactlyAtTheCapIsNotTruncated() async throws {
        let runner = Self.streamed { _ in Self.generated(LeoGitWorkspace.fileLimit) + [.exit(0)] }
        let list = try await Self.workspace(runner).listFiles(scope: .workspace)
        #expect(list.paths.count == LeoGitWorkspace.fileLimit)
        #expect(!list.isTruncated)
    }

    @Test func underCapOutputIsUnchangedAndAPathSplitAcrossChunksJoins() async throws {
        let runner = Self.streamed { _ in [.text("a.swift\u{0}b/c.sw"), .text("ift\u{0}d.txt"), .exit(0)] }
        let list = try await Self.workspace(runner).listFiles(scope: .workspace)
        #expect(list.paths == ["a.swift", "b/c.swift", "d.txt"])
        #expect(!list.isTruncated)
    }

    @Test func aTrippedOutputCeilingReturnsTruncatedNotAnError() async throws {
        let runner = Self.streamed { _ in [.text("a\u{0}b\u{0}"), .fail(.outputTooLarge)] }
        let list = try await Self.workspace(runner).listFiles(scope: .workspace)
        #expect(list.paths == ["a", "b"])
        #expect(list.isTruncated)
    }

    @Test func aFailingListingStillThrows() async throws {
        let runner = Self.streamed { _ in [.exit(128, stderr: "fatal: bad")] }
        await #expect(throws: LeoGitError.failed(status: 128, stderr: "fatal: bad")) {
            try await Self.workspace(runner).listFiles(scope: .workspace)
        }
    }

    // MARK: Merge conflicts

    @Test func anUnmergedPathListedPerStageAppearsOnceInFirstSeenOrder() async throws {
        let runner = Self.streamed { _ in
            [.text("a.txt\u{0}conflict.txt\u{0}conflict.txt\u{0}conflict.txt\u{0}b.txt\u{0}a.txt\u{0}"), .exit(0)]
        }
        let loaded = try await LeoFileListSource.load(workspace: Self.workspace(runner), files: TreeFiles())
        #expect(loaded.list.paths == ["a.txt", "conflict.txt", "b.txt"])
    }

    @Test func theCapCountsUniquePaths() async throws {
        // Every path appears three times: 200,000 unique paths fit; the 200,001st does not.
        let runner = Self.streamed { _ in
            let triple = (0..<(LeoGitWorkspace.fileLimit + 1)).map { "f\($0)\u{0}f\($0)\u{0}f\($0)\u{0}" }
            return stride(from: 0, to: triple.count, by: 1_000).map { .text(triple[$0..<min($0 + 1_000, triple.count)].joined()) } + [.hang]
        }
        let list = try await Self.workspace(runner).listFiles(scope: .workspace)
        #expect(list.paths.count == LeoGitWorkspace.fileLimit)
        #expect(list.isTruncated)
    }
}
