import Foundation
import Testing

@testable import LeoKit

struct LeoUnifiedDiffParserTests {
    static let versions = LeoGitFixtures.versions()

    static func diffs(_ version: String, _ name: String) throws -> [String: LeoFileDiff] {
        let parsed = try LeoUnifiedDiffParser.parse(LeoGitFixtures.data(version, name))
        return Dictionary(uniqueKeysWithValues: parsed.map { ($0.path, $0) })
    }

    static func parse(_ text: String) throws -> [LeoFileDiff] {
        try LeoUnifiedDiffParser.parse(Data(text.utf8))
    }

    // MARK: Fixture-backed shapes

    @Test(arguments: versions)
    func parsesTheWholeCaseFixtureWithoutDroppingFiles(version: String) throws {
        let files = try Self.diffs(version, "diffcases.diff-head")
        #expect(
            Set(files.keys) == [
                "binary.bin", "crlf.txt", "delete.txt", "empty-new.txt", "func.c", "latin1.txt", "mode.sh",
                "modify.txt", "noeol.txt", "oneline.txt", "rename-edit-new.txt", "rename-same-new.txt", "sub", "ünï.txt",
            ])
    }

    @Test(arguments: versions)
    func modifiedFileHasTwoHunksWithNumberedLines(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["modify.txt"])
        #expect(diff.status == .modified)
        #expect(diff.hunks.count == 2)
        let first = diff.hunks[0]
        #expect((first.oldStart, first.oldCount, first.newStart, first.newCount) == (1, 6, 1, 6))
        let removed = try #require(first.lines.first { $0.kind == .removed })
        #expect(removed.text == "base 3")
        #expect(removed.oldNumber == 3)
        #expect(removed.newNumber == nil)
        let added = try #require(first.lines.first { $0.kind == .added })
        #expect(added.text == "base three")
        #expect(added.newNumber == 3)
        #expect(added.oldNumber == nil)
        let context = first.lines[0]
        #expect(context.kind == .context)
        #expect((context.oldNumber, context.newNumber) == (1, 1))
        // The second hunk adds a line at the end; git reports the nearest "function" line as its symbol.
        let second = diff.hunks[1]
        #expect((second.oldStart, second.oldCount, second.newStart, second.newCount) == (10, 3, 10, 4))
        #expect(second.symbol == "base 9")
    }

    @Test(arguments: versions)
    func renameWithEditKeepsBothPathsAndSimilarity(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["rename-edit-new.txt"])
        #expect(diff.status == .renamed)
        #expect(diff.oldPath == "rename-edit-old.txt")
        #expect(diff.similarity == 94)
        #expect(diff.hunks.count == 1)
        #expect(diff.hunks[0].lines.last?.text == "edit")
    }

    @Test(arguments: versions)
    func pureRenameHasNoHunksButBothPaths(version: String) throws {
        // No ---/+++ lines here: the paths come from `rename from` / `rename to`.
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["rename-same-new.txt"])
        #expect(diff.status == .renamed)
        #expect(diff.oldPath == "rename-same-old.txt")
        #expect(diff.similarity == 100)
        #expect(diff.hunks.isEmpty)
    }

    @Test(arguments: versions)
    func binaryFileIsFlaggedWithoutHunks(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["binary.bin"])
        #expect(diff.isBinary)
        #expect(diff.hunks.isEmpty)
        #expect(diff.status == .modified)
    }

    @Test(arguments: versions)
    func modeOnlyChangeRecordsBothModes(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["mode.sh"])
        #expect(diff.oldMode == "100644")
        #expect(diff.newMode == "100755")
        #expect(diff.hunks.isEmpty)
        #expect(!diff.isBinary)
    }

    @Test(arguments: versions)
    func submodulePointerChangeIsFlagged(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["sub"])
        #expect(diff.isSubmodule)
        #expect(diff.hunks.count == 1)
        #expect(diff.hunks[0].lines.map(\.kind) == [.removed, .added])
        #expect(diff.hunks[0].lines[0].text.hasPrefix("Subproject commit "))
    }

    @Test(arguments: versions)
    func noNewlineAtEndOfFileMarkerIsItsOwnLine(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["noeol.txt"])
        let lines = diff.hunks[0].lines
        #expect(lines.map(\.kind) == [.context, .context, .removed, .noNewlineMarker, .added, .noNewlineMarker])
        #expect(lines[3].oldNumber == nil && lines[3].newNumber == nil)
        // The markers don't shift numbering: `changed` is new line 3.
        #expect(lines[4].newNumber == 3)
        #expect(lines[3].text == "\\ No newline at end of file")
    }

    @Test(arguments: versions)
    func contentLinesStartingWithABackslashAreNotNoNewlineMarkers(version: String) throws {
        // `\ literal backslash line` is context and `+\ No newline at end of file` is an added
        // line; only a line whose first byte is the backslash is git's marker.
        let diff = try #require(Self.diffs(version, "backslash.diff-head")["bs.txt"])
        let lines = diff.hunks[0].lines
        #expect(lines.map(\.kind) == [.context, .context, .added, .added, .context])
        #expect(lines[1].text == "\\ literal backslash line")
        #expect(lines[3].text == "\\ No newline at end of file")
        #expect(lines[3].newNumber == 4)
    }

    @Test(arguments: versions)
    func crlfLinesKeepTheirCarriageReturn(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["crlf.txt"])
        #expect(diff.hunks[0].lines.map(\.text) == ["one\r", "two\r", "CHANGED\r", "three\r"])
        #expect(diff.isValidUTF8)
    }

    @Test(arguments: versions)
    func hunkHeaderSymbolIsCapturedAndMayBeEmpty(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["func.c"])
        #expect(diff.hunks.count == 2)
        #expect(diff.hunks[0].symbol == "")
        #expect(diff.hunks[1].symbol == "static int add(int a, int b)")
    }

    @Test(arguments: versions)
    func hunkHeaderWithoutCountsDefaultsToOne(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["oneline.txt"])
        let hunk = diff.hunks[0]
        #expect((hunk.oldStart, hunk.oldCount, hunk.newStart, hunk.newCount) == (1, 1, 1, 1))
    }

    @Test(arguments: versions)
    func newAndDeletedEmptyFilesHaveNoHunks(version: String) throws {
        let added = try #require(Self.diffs(version, "diffcases.diff-head")["empty-new.txt"])
        #expect(added.status == .added)
        #expect(added.newMode == "100644")
        #expect(added.hunks.isEmpty)

        let deleted = try #require(Self.diffs(version, "empty-deleted.diff-head")["empty.txt"])
        #expect(deleted.status == .deleted)
        #expect(deleted.oldMode == "100644")
        #expect(deleted.hunks.isEmpty)
    }

    @Test(arguments: versions)
    func deletedFileUsesItsOldPath(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["delete.txt"])
        #expect(diff.status == .deleted)
        #expect(diff.hunks[0].newCount == 0)
        #expect(diff.hunks[0].lines.map(\.kind) == [.removed])
    }

    @Test(arguments: versions)
    func unicodePathsAreVerbatimUnderQuotepathOff(version: String) throws {
        let diff = try #require(Self.diffs(version, "diffcases.diff-head")["ünï.txt"])
        #expect(diff.hunks.count == 1)
    }

    @Test(arguments: versions)
    func nonUTF8BodyClearsTheValidityFlag(version: String) throws {
        let files = try Self.diffs(version, "diffcases.diff-head")
        #expect(files["latin1.txt"]?.isValidUTF8 == false)
        #expect(files["modify.txt"]?.isValidUTF8 == true)
    }

    @Test(arguments: versions)
    func hostilePathsComeBackExactly(version: String) throws {
        let files = try Self.diffs(version, "hostile.diff-head")
        #expect(Set(files.keys) == LeoGitStatusParserTests.hostileNames)
        #expect(files["a\"b"]?.hunks.count == 1)
        #expect(files["new\nline"]?.hunks.count == 1)
    }

    @Test(arguments: versions)
    func pathWithASpaceDropsGitsTrailingTab(version: String) throws {
        let diff = try #require(Self.diffs(version, "hostile.diff-head")["sp ace"])
        #expect(diff.path == "sp ace")
        let dollar = try #require(Self.diffs(version, "hostile.diff-head")["$(touch pwned)"])
        #expect(dollar.path == "$(touch pwned)")
    }

    @Test(arguments: versions)
    func conflictedDiffAgainstHeadParses(version: String) throws {
        let diff = try #require(Self.diffs(version, "status-conflict.diff-head")["c.txt"])
        #expect(diff.hunks[0].lines.filter { $0.kind == .added }.count == 4)
    }

    @Test(arguments: versions)
    func showOutputOfRootAndMergeCommitsParses(version: String) throws {
        let root = try #require(Self.diffs(version, "history.show-root")["root.txt"])
        #expect(root.status == .added)
        let merge = try Self.diffs(version, "history.show-merge")
        #expect(Set(merge.keys) == ["feature.txt"])
    }

    // MARK: Inline

    @Test func quotedNamesInTheHeaderFallBackWhenThereAreNoMinusPlusLines() throws {
        // A mode-only change on a hostile name has neither ---/+++ nor rename lines.
        let diff = try #require(Self.parse("""
            diff --git "a/a\\"b" "b/a\\"b"
            old mode 100644
            new mode 100755

            """).first)
        #expect(diff.path == "a\"b")
        #expect(diff.newMode == "100755")
    }

    @Test func headerFallbackSplitsEqualPathsThatContainSpacesAndB() throws {
        let diff = try #require(Self.parse("""
            diff --git a/x b/y b/x b/y
            old mode 100644
            new mode 100755

            """).first)
        #expect(diff.path == "x b/y")
    }

    @Test func malformedHunkThrows() {
        #expect(throws: LeoGitParseError.self) {
            try Self.parse("""
                diff --git a/f b/f
                index 1..2 100644
                --- a/f
                +++ b/f
                @@ -1,3 +1,3 @@
                 one
                -two

                """)
        }
    }

    @Test func garbageInsideAHunkThrows() {
        #expect(throws: LeoGitParseError.self) {
            try Self.parse("""
                diff --git a/f b/f
                --- a/f
                +++ b/f
                @@ -1,2 +1,2 @@
                 one
                oops
                """)
        }
    }

    @Test func emptyInputIsNoFiles() throws {
        #expect(try Self.parse("").isEmpty)
    }

    @Test func linesBeforeTheFirstFileAreIgnored() throws {
        let files = try Self.parse("* Unmerged path c.txt\ndiff --git a/c.txt b/c.txt\n--- a/c.txt\n+++ b/c.txt\n@@ -1 +1 @@\n-a\n+b\n")
        #expect(files.map(\.path) == ["c.txt"])
    }
}

extension LeoUnifiedDiffParserTests {
    @Test(arguments: versions)
    func aLeadingBOMSurvivesOnContextAddedAndRemovedLines(version: String) throws {
        let files = try Self.diffs(version, "bom.diff-head")
        let context = try #require(files["ctx.txt"]?.hunks[0].lines[0])
        #expect(context.kind == .context && context.text == "\u{FEFF}ctx 1")
        let removed = try #require(files["rem.txt"]?.hunks[0].lines[0])
        #expect(removed.kind == .removed && removed.text == "\u{FEFF}gone")
        let added = try #require(files["add.txt"]?.hunks[0].lines[0])
        #expect(added.kind == .added && added.text == "\u{FEFF}new")
        #expect(files["ctx.txt"]?.isValidUTF8 == true)
    }

    @Test(arguments: versions)
    func nonUTF8LineStillDecodesLossilyAndClearsValidity(version: String) throws {
        let bad = try #require(Self.diffs(version, "bom.diff-head")["bad.txt"])
        #expect(!bad.isValidUTF8)
        #expect(bad.hunks[0].lines.map(\.text) == ["ok", "\u{FFFD}bad", "\u{FFFD}BAD"])
    }
}

extension LeoUnifiedDiffParserTests {
    static let paddedNames = ["s d/é.txt", "sp \"q\".txt", "only space.txt", "new \"q\" name.txt", "new \"r\" name.txt"]

    @Test(arguments: versions, ["quotedtab.diff-head", "quotedtab.diff-head-quotepath"])
    func quotedAndTabPaddedNamesComeOutBare(version: String, fixture: String) throws {
        let files = try Self.diffs(version, fixture)
        #expect(Set(files.keys) == Set(Self.paddedNames))
        // A name git quotes and pads with a TAB loses both, plus the b/ prefix.
        #expect(files["sp \"q\".txt"]?.hunks.count == 1)
        let renamed = try #require(files["new \"q\" name.txt"])
        #expect(renamed.oldPath == "old \"q\" name.txt")
        #expect(renamed.hunks.count == 1)
    }

    @Test(arguments: versions)
    func pureRenameOfQuotedNamesUsesTheRenameLines(version: String) throws {
        let diff = try #require(Self.diffs(version, "quotedtab.diff-head")["new \"r\" name.txt"])
        #expect(diff.status == .renamed)
        #expect(diff.oldPath == "old \"r\" name.txt")
        #expect(diff.hunks.isEmpty)
    }
}
