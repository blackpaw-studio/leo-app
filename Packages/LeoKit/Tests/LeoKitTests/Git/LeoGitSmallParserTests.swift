import Foundation
import Testing

@testable import LeoKit

struct LeoGitNumstatTests {
    static let versions = LeoGitFixtures.versions()

    @Test(arguments: versions)
    func renameAndBinary(version: String) throws {
        let rows = try LeoGitNumstatParser.parse(LeoGitFixtures.data(version, "diffcases.numstat"))
        let byPath = Dictionary(uniqueKeysWithValues: rows.map { ($0.path, $0) })

        let binary = try #require(byPath["binary.bin"])
        #expect(binary.added == nil)
        #expect(binary.deleted == nil)

        let rename = try #require(byPath["rename-edit-new.txt"])
        #expect(rename.oldPath == "rename-edit-old.txt")
        #expect(rename.added == 1)
        #expect(rename.deleted == 0)

        let pure = try #require(byPath["rename-same-new.txt"])
        #expect(pure.oldPath == "rename-same-old.txt")
        #expect(pure.added == 0 && pure.deleted == 0)

        #expect(byPath["modify.txt"]?.added == 2)
        #expect(byPath["modify.txt"]?.deleted == 1)
        #expect(byPath["modify.txt"]?.oldPath == nil)
        #expect(byPath["ünï.txt"]?.added == 1)
        #expect(rows.count == byPath.count, "a rename's two paths must not become two rows")
    }

    @Test(arguments: versions)
    func hostileNamesAreNotQuotedUnderZ(version: String) throws {
        let rows = try LeoGitNumstatParser.parse(LeoGitFixtures.data(version, "hostile.numstat"))
        #expect(Set(rows.map(\.path)) == LeoGitStatusParserTests.hostileNames)
        #expect(rows.allSatisfy { $0.added == 1 && $0.deleted == 0 })
    }

    @Test func truncatedRenameThrows() {
        #expect(throws: LeoGitParseError.self) {
            try LeoGitNumstatParser.parse(Data("1\t0\t\0only-old\0".utf8))
        }
        #expect(throws: LeoGitParseError.self) { try LeoGitNumstatParser.parse(Data("nonsense\0".utf8)) }
    }

    @Test func totalsSkipBinaryFiles() throws {
        let rows = try LeoGitNumstatParser.parse(Data("3\t1\ta\0-\t-\tb.bin\0".utf8))
        #expect(LeoGitNumstatParser.totals(rows) == .init(added: 3, deleted: 1, files: 2))
    }
}

struct LeoGitLogTests {
    @Test(arguments: LeoGitFixtures.versions())
    func parsesNewestFirstCommits(version: String) throws {
        let commits = try LeoGitLogParser.parse(LeoGitFixtures.data(version, "history.log"))
        #expect(commits.map(\.subject) == ["Merge feature", "main-side", "feature"])
        #expect(commits[0].author == "Fixture Author")
        #expect(commits[0].authorTime == Date(timeIntervalSince1970: 1_578_182_400))
        #expect(commits[0].sha.count == 40)
        #expect(commits[0].shortSha == String(commits[0].sha.prefix(7)))
    }

    @Test func emptySubjectAndEmptyOutputAreHandled() throws {
        let one = "\(String(repeating: "a", count: 40))\0aaaaaaa\0Me\0100\0\0\0"
        let commits = try LeoGitLogParser.parse(Data(one.utf8))
        #expect(commits.map(\.subject) == [""])
        #expect(try LeoGitLogParser.parse(Data()).isEmpty)
    }

    @Test func truncatedRecordThrows() {
        #expect(throws: LeoGitParseError.self) { try LeoGitLogParser.parse(Data("abc\0def\0".utf8)) }
    }
}

struct LeoGitBlameTests {
    @Test(arguments: LeoGitFixtures.versions())
    func newestCommitWinsAcrossLines(version: String) throws {
        let blame = try LeoGitBlameParser.parse(LeoGitFixtures.data(version, "blame.blame"))
        #expect(blame.lines.map(\.finalLine) == [1, 2, 3])
        // Lines 1 and 3 come from the first commit, line 2 from the second.
        #expect(blame.lines[0].sha == blame.lines[2].sha)
        #expect(blame.lines[1].sha != blame.lines[0].sha)
        #expect(blame.lines[0].committerTime == 1_577_923_200)
        #expect(blame.lines[1].committerTime == 1_578_009_600)
        #expect(blame.newestCommit == blame.lines[1].sha)
    }

    @Test(arguments: LeoGitFixtures.versions())
    func singleLineRange(version: String) throws {
        let blame = try LeoGitBlameParser.parse(LeoGitFixtures.data(version, "blame.blame-line2"))
        #expect(blame.lines.count == 1)
        #expect(blame.newestCommit == blame.lines[0].sha)
    }

    @Test func emptyOutputHasNoNewestCommit() throws {
        #expect(try LeoGitBlameParser.parse(Data()).newestCommit == nil)
    }

    @Test func contentLineThatLooksLikeAHeaderIsNotMisread() throws {
        let sha = String(repeating: "b", count: 40)
        let text = "\(sha) 1 1 1\ncommitter-time 5\nfilename f\n\t\(sha) 9 9 9\n"
        let blame = try LeoGitBlameParser.parse(Data(text.utf8))
        #expect(blame.lines.count == 1)
        #expect(blame.lines[0].committerTime == 5)
    }

    @Test func headerForUnseenShaWithoutCommitterTimeThrows() {
        let sha = String(repeating: "c", count: 40)
        #expect(throws: LeoGitParseError.self) {
            try LeoGitBlameParser.parse(Data("\(sha) 1 1 1\nfilename f\n\tline\n".utf8))
        }
    }
}
