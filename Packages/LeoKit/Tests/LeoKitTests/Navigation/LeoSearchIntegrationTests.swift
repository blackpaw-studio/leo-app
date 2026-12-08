#if os(macOS)
import Foundation
import Testing

@testable import LeoKit

/// rg and the git grep fallback, run for real over one repository, find the same lines.
@Suite(.enabled(if: LeoTestProcessRunner.gitIsInstalled && LeoTestProcessRunner.ripgrepIsInstalled))
struct LeoSearchIntegrationTests {
    /// The same host with rg uninstalled, so the workspace falls back to git grep.
    struct WithoutRipgrep: LeoCommandRunner {
        let inner: LeoTestProcessRunner

        func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
            if command.argv.first == "rg" { throw .toolMissing("rg") }
            return try await inner.run(command)
        }
    }

    /// One matching line as both engines can report it: git grep keeps only a line's first range.
    struct Hit: Hashable {
        let path: String
        let line: Int
        let text: String
        let firstRange: Range<Int>?
    }

    static func hits(
        _ runner: any LeoCommandRunner, root: URL, _ query: LeoSearchQuery
    ) async throws -> (hits: Set<Hit>, engine: LeoSearchEngine?) {
        let workspace = LeoGitWorkspace(runner: runner, directory: root.path, versionCache: LeoGitVersionCache(), sleep: { _ in })
        var hits = Set<Hit>()
        var engine: LeoSearchEngine?
        for try await update in workspace.searchStream(query) {
            switch update {
            case .file(let file):
                for match in file.matches {
                    hits.insert(Hit(path: file.path, line: match.line, text: match.lineText, firstRange: match.ranges.first))
                }
            case .finished(let summary):
                engine = summary.engine
            }
        }
        return (hits, engine)
    }

    static let queries = [
        LeoSearchQuery(pattern: "ne+dle", isRegex: true),
        LeoSearchQuery(pattern: "Needle", matchCase: true),
        LeoSearchQuery(pattern: "needle", includeGlobs: ["*.swift"], excludeGlobs: ["sub/**"]),
    ]

    @Test(arguments: queries)
    func rgAndGitGrepReturnSameMatches(query: LeoSearchQuery) async throws {
        let repo = try await LeoGitWorkspaceIntegrationTests.Repo.make()
        try FileManager.default.createDirectory(at: repo.root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try repo.write("a.swift", "let needle = 1\nlet Needle = 2\nneedle and needle\n")
        try repo.write("b.txt", "neeedle here\nnothing\n")
        try repo.write("sub/c.swift", "needle in sub\n")
        try repo.write("d.swift", "haystack\n")
        try await repo.commitAll("tree")

        let ripgrep = try await Self.hits(repo.runner, root: repo.root, query)
        let gitGrep = try await Self.hits(WithoutRipgrep(inner: repo.runner), root: repo.root, query)
        #expect(ripgrep.engine == .ripgrep)
        #expect(gitGrep.engine == .gitGrep)
        #expect(!ripgrep.hits.isEmpty)
        #expect(ripgrep.hits == gitGrep.hits)
        for excluded in query.excludeGlobs.map({ String($0.prefix { $0 != "*" }) }) {
            #expect(!ripgrep.hits.contains { $0.path.hasPrefix(excluded) }, "rg searched excluded \(excluded)")
            #expect(!gitGrep.hits.contains { $0.path.hasPrefix(excluded) }, "git grep searched excluded \(excluded)")
        }
    }
}
#endif
