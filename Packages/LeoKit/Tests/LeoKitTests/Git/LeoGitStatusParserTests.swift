import Foundation
import Testing

@testable import LeoKit

struct LeoGitStatusParserTests {
    static let versions = LeoGitFixtures.versions()
    static let hostileNames: Set<String> = [
        "-rf", "--force", "$(touch pwned)", "a\"b", "a'b", "new\nline", ":(top)x", "*", "sp ace",
        "back\\slash", "tab\there", "ünï",
    ]

    static func parse(_ version: String, _ scenario: String) throws -> LeoGitStatus {
        try LeoGitStatusParser.parse(LeoGitFixtures.data(version, scenario))
    }

    @Test(arguments: versions)
    func parsesEveryOrdinaryShape(version: String) throws {
        let status = try Self.parse(version, "status-basic.status")
        let byPath = Dictionary(uniqueKeysWithValues: status.entries.map { ($0.path, $0) })

        #expect(byPath["added.txt"]?.index == "A")
        #expect(byPath["added.txt"]?.worktree == ".")
        #expect(byPath["delete.txt"]?.index == "D")
        #expect(byPath["mixed.txt"]?.index == "M")
        #expect(byPath["mixed.txt"]?.worktree == "M")
        #expect(byPath["modify.txt"]?.index == "M")
        #expect(byPath["modify.txt"]?.worktree == ".")
        #expect(byPath["untracked.txt"]?.kind == .untracked)
        #expect(byPath["mode.sh"]?.modes == LeoGitFileModes(head: "100644", index: "100644", worktree: "100755"))
        #expect(byPath["ignored/skipped.txt"] == nil, "ignored files are only listed with --ignored")
        #expect(byPath.count == 7)
        #expect(byPath["modify.txt"]?.headOID?.count == 40)
        #expect(byPath["added.txt"]?.headOID == String(repeating: "0", count: 40))
    }

    @Test(arguments: versions)
    func parsesRenameWithOriginalPath(version: String) throws {
        let status = try Self.parse(version, "status-basic.status")
        let rename = try #require(status.entries.first { $0.path == "rename-new.txt" })
        #expect(rename.kind == .renamed(from: "rename-old.txt", score: 94, isCopy: false))
        #expect(rename.index == "R")
        // The original path is its own record: it must not also appear as an entry.
        #expect(!status.entries.contains { $0.path == "rename-old.txt" })
    }

    @Test(arguments: versions)
    func parsesIgnoredEntries(version: String) throws {
        let status = try Self.parse(version, "status-basic.status-ignored")
        #expect(status.entries.contains { $0.path == "ignored/skipped.txt" && $0.kind == .ignored })
    }

    @Test(arguments: versions)
    func parsesUnbornAndDetachedHeaders(version: String) throws {
        let unborn = try Self.parse(version, "status-unborn.status-empty")
        #expect(unborn.branch.oid == .initial)
        #expect(unborn.branch.head == .branch("main"))
        #expect(unborn.entries.isEmpty)

        let staged = try Self.parse(version, "status-unborn.status")
        #expect(staged.entries.map(\.path).sorted() == ["first.txt", "loose.txt"])

        let detached = try Self.parse(version, "status-detached.status")
        #expect(detached.branch.head == .detached)
        guard case .commit(let oid) = detached.branch.oid else {
            Issue.record("a detached HEAD still has a commit")
            return
        }
        #expect(oid.count == 40)
    }

    @Test(arguments: versions)
    func parsesUpstreamAheadBehind(version: String) throws {
        let status = try Self.parse(version, "status-upstream.status")
        #expect(status.branch.upstream == "origin/main")
        #expect(status.branch.ahead == 1)
        #expect(status.branch.behind == 1)
    }

    @Test(arguments: versions)
    func pathsWithSpacesQuotesAndNewlinesSurviveVerbatim(version: String) throws {
        let status = try Self.parse(version, "hostile.status")
        #expect(Set(status.entries.map(\.path)) == Self.hostileNames)
        #expect(status.entries.count == Self.hostileNames.count)
    }

    @Test(arguments: versions)
    func parsesUnmergedEntry(version: String) throws {
        let status = try Self.parse(version, "status-conflict.status")
        let entry = try #require(status.entries.first)
        #expect(entry.path == "c.txt")
        #expect(entry.index == "U")
        #expect(entry.worktree == "U")
        guard case .unmerged(let info) = entry.kind else {
            Issue.record("expected an unmerged entry")
            return
        }
        #expect(info.baseOID.count == 40)
        #expect(Set([info.baseOID, info.oursOID, info.theirsOID]).count == 3)
    }

    @Test(arguments: versions)
    func parsesSubmoduleState(version: String) throws {
        let status = try Self.parse(version, "diffcases.status")
        let sub = try #require(status.entries.first { $0.path == "sub" })
        // The pointer change is staged, so the worktree-vs-index flags (`S...`) are all clear.
        #expect(sub.submodule == LeoGitSubmoduleState(commitChanged: false, hasTrackedChanges: false, hasUntrackedChanges: false))
        #expect(sub.index == "M")
        #expect(status.entries.first { $0.path == "modify.txt" }?.submodule == nil)
    }

    @Test func truncatedRecordThrows() {
        // A rename record whose original-path record is missing.
        let rename = "2 R. N... 100644 100644 100644 \(String(repeating: "a", count: 40)) \(String(repeating: "b", count: 40)) R94 new.txt"
        #expect(throws: LeoGitParseError.truncated("rename entry without original path")) {
            try LeoGitStatusParser.parse(Data((rename + "\0").utf8))
        }
        #expect(throws: LeoGitParseError.self) {
            try LeoGitStatusParser.parse(Data("1 M. N... 100644\0".utf8))
        }
    }

    @Test func unknownRecordThrows() {
        #expect(throws: LeoGitParseError.self) { try LeoGitStatusParser.parse(Data("Z what\0".utf8)) }
    }

    @Test func emptyOutputIsAnEmptyStatus() throws {
        let status = try LeoGitStatusParser.parse(Data())
        #expect(status.entries.isEmpty)
    }

    // MARK: Non-UTF-8 names

    private static func ordinaryRecord(path: [UInt8]) -> Data {
        var record = Data("1 .M N... 100644 100644 100644 \(String(repeating: "a", count: 40)) \(String(repeating: "b", count: 40)) ".utf8)
        record.append(contentsOf: path)
        record.append(0)
        return record
    }

    @Test func aNonUTF8NameIsFlaggedLossyAndNeverMatchesItsReplacementCharacterTwin() throws {
        var data = Self.ordinaryRecord(path: Array("victim".utf8) + [0xFF] + Array(".txt".utf8))
        data.append(Self.ordinaryRecord(path: Array("victim\u{FFFD}.txt".utf8)))
        data.append(Self.ordinaryRecord(path: Array("plain.txt".utf8)))

        let entries = try LeoGitStatusParser.parse(data).entries
        #expect(entries.count == 3)
        let lossy = try #require(entries.first { $0.pathIsLossy })
        let twin = try #require(entries.first { $0.path == "victim\u{FFFD}.txt" && !$0.pathIsLossy })
        #expect(lossy != twin, "same decoded text, different files: their identities must differ")
        #expect(entries.filter(\.pathIsLossy).count == 1)
        #expect(entries.first { $0.path == "plain.txt" }?.pathIsLossy == false)
    }

    @Test func aRenameWithANonUTF8SourceIsFlaggedLossy() throws {
        var data = Data("2 R. N... 100644 100644 100644 \(String(repeating: "a", count: 40)) \(String(repeating: "b", count: 40)) R100 new.txt".utf8)
        data.append(0)
        data.append(contentsOf: Array("old".utf8) + [0xFE])
        data.append(0)

        let entry = try #require(try LeoGitStatusParser.parse(data).entries.first)
        #expect(entry.pathIsLossy)
    }
}
