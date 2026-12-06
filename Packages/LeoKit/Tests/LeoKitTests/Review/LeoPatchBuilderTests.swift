import Foundation
import Testing

@testable import LeoKit

struct LeoPatchBuilderTests {
    static func lines(_ range: ClosedRange<Int>, eol: String = "\n", replacing: [Int: String] = [:]) -> String {
        range.map { (replacing[$0] ?? "line \($0)") + eol }.joined()
    }

    static func hunks(_ old: String, _ new: String) throws -> [LeoHunk] {
        guard case .hunks(let hunks) = try LeoHunkBuilder.hunks(old: old, new: new, context: 3) else {
            Issue.record("unexpected .tooLarge")
            return []
        }
        return hunks
    }

    // MARK: Revert (pure)

    @Test func revertRestoresBaseLines() throws {
        let base = Self.lines(1...40)
        let current = Self.lines(1...40, replacing: [4: "four", 30: "thirty"])
        let found = try Self.hunks(base, current)
        #expect(found.count == 2)

        let first = LeoPatchBuilder.revert(hunk: found[0], from: base, shownIn: current, in: current)
        #expect(first == .applied(Self.lines(1...40, replacing: [30: "thirty"])))

        // Reverting the second after the first still lands: the text it matches hasn't moved.
        guard case .applied(let afterFirst) = first else { return }
        #expect(LeoPatchBuilder.revert(hunk: found[1], from: base, shownIn: current, in: afterFirst) == .applied(base))
    }

    @Test func revertFollowsTheHunkWhenLinesWereAddedAbove() throws {
        let base = Self.lines(1...40)
        let current = Self.lines(1...40, replacing: [30: "thirty"])
        let hunk = try #require(try Self.hunks(base, current).first)
        let shifted = "new a\nnew b\n" + current
        #expect(LeoPatchBuilder.revert(hunk: hunk, from: base, shownIn: current, in: shifted) == .applied("new a\nnew b\n" + base))
    }

    @Test func revertKeepsCRLFAndMissingFinalNewline() throws {
        let base = Self.lines(1...20, eol: "\r\n")
        let crlf = Self.lines(1...20, eol: "\r\n", replacing: [10: "ten"])
        let crlfHunk = try #require(try Self.hunks(base, crlf).first)
        #expect(LeoPatchBuilder.revert(hunk: crlfHunk, from: base, shownIn: crlf, in: crlf) == .applied(base))

        let plainBase = "a\nb\nc"
        let appended = "a\nb\nc\nd"
        let tail = try #require(try Self.hunks(plainBase, appended).first)
        #expect(LeoPatchBuilder.revert(hunk: tail, from: plainBase, shownIn: appended, in: appended) == .applied(plainBase))
        let dropped = "a\nb\nc\n"
        let newline = try #require(try Self.hunks(plainBase, dropped).first)
        #expect(LeoPatchBuilder.revert(hunk: newline, from: plainBase, shownIn: dropped, in: dropped) == .applied(plainBase))
    }

    @Test func revertReportsNoLongerApplies() throws {
        let base = Self.lines(1...40)
        let current = Self.lines(1...40, replacing: [30: "thirty"])
        let hunk = try #require(try Self.hunks(base, current).first)

        // The agent edited the very lines the hunk shows.
        let edited = Self.lines(1...40, replacing: [30: "thirty, again"])
        #expect(LeoPatchBuilder.revert(hunk: hunk, from: base, shownIn: current, in: edited) == .noLongerApplies)
        // Its surrounding context changed.
        let context = Self.lines(1...40, replacing: [30: "thirty", 31: "changed"])
        #expect(LeoPatchBuilder.revert(hunk: hunk, from: base, shownIn: current, in: context) == .noLongerApplies)
        // The hunk is no longer in the file at all.
        #expect(LeoPatchBuilder.revert(hunk: hunk, from: base, shownIn: current, in: "unrelated\n") == .noLongerApplies)
        // The base isn't the text the hunk was computed from.
        #expect(LeoPatchBuilder.revert(hunk: hunk, from: Self.lines(1...40, replacing: [29: "x"]), shownIn: current, in: current) == .noLongerApplies)
    }

    @Test func revertRefusesAnAmbiguousShiftedMatch() throws {
        let base = "x\n"
        let current = "x\ny\n"
        let hunk = try #require(try Self.hunks(base, current).first)
        // At its own position the hunk no longer matches, and "x\ny\n" occurs twice elsewhere.
        let twice = "p\nx\ny\nq\nx\ny\n"
        #expect(LeoPatchBuilder.revert(hunk: hunk, from: base, shownIn: current, in: twice) == .noLongerApplies)
    }

    @Test func refusesToSplitAHunkThatHasANoNewlineMarker() throws {
        let text = """
            diff --git a/f b/f
            --- a/f
            +++ b/f
            @@ -1,3 +1,3 @@
            -a
            +A
             b
            -c
            \\ No newline at end of file
            +C
            \\ No newline at end of file

            """
        let file = try #require(try LeoUnifiedDiffParser.parse(Data(text.utf8)).first)
        // Line 1 alone would need the end-of-file pair torn apart, so nothing is built.
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: file, within: 1..<2) == nil)
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: file, within: 1..<4) != nil)
    }

    @Test func addsAndDeletesNeedAValidModeOrAreRefused() {
        let added = Self.addedFile(path: "a.txt", text: "x\n", mode: nil)
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: added, within: 1..<2) == nil)
        #expect(LeoPatchBuilder.unstagePatch(path: "a.txt", head: nil, index: "x\n", within: 0..<0) == nil)
        #expect(LeoPatchBuilder.unstagePatch(path: "a.txt", head: "x\n", index: nil, within: 1..<2) == nil)
        for bad in ["", "abc", "160000", "100644 "] {
            #expect(LeoPatchBuilder.unstagePatch(path: "a.txt", head: "x\n", index: nil, mode: bad, within: 1..<2) == nil, "\(bad)")
        }
        for good in ["100644", "100755", "120000"] {
            #expect(LeoPatchBuilder.unstagePatch(path: "a.txt", head: "x\n", index: nil, mode: good, within: 1..<2) != nil, "\(good)")
        }
        // A modification doesn't carry a mode, so it needs none.
        #expect(LeoPatchBuilder.unstagePatch(path: "a.txt", head: "x\n", index: "y\n", within: 1..<2) != nil)
    }

    /// Two identical stanzas; the user's edit made the first one match the second. Once the first is
    /// edited again the hunk's lines occur once in the file, but they are the *other* stanza's: a
    /// shifted match is only trusted when the lines were unique when the hunk was computed.
    @Test func revertRefusesAShiftedMatchThatWasNeverUnique() throws {
        func stanza(_ port: String) -> String {
            "service:\n  name: web\n  image: app\n  port: \(port)\n  tls: true\n  retries: 3\n  done: yes\n"
        }
        let base = stanza("1") + stanza("2")
        let shown = stanza("2") + stanza("2")
        let hunk = try #require(try Self.hunks(base, shown).first)
        #expect(LeoPatchBuilder.revert(hunk: hunk, from: base, shownIn: shown, in: shown) == .applied(base))

        // The first stanza was edited again while the hunk was on screen.
        let stale = stanza("99") + stanza("2")
        #expect(LeoPatchBuilder.revert(hunk: hunk, from: base, shownIn: shown, in: stale) == .noLongerApplies)
    }

    // MARK: Refusals (pure)

    @Test func refusesPathsThatCantBeAddressed() throws {
        let diff = Self.addedFile(path: "bad\u{FFFD}.txt", text: "hello\n")
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: diff, within: 1..<2) == nil)
        #expect(LeoPatchBuilder.unstagePatch(path: "bad\u{FFFD}.txt", head: nil, index: "hello\n", within: 1..<2) == nil)
        #expect(LeoPatchBuilder.unstagePatch(path: "ok.txt", oldPath: "bad\u{FFFD}.txt", head: "a\n", index: "b\n", within: 1..<2) == nil)
        // The same diff with a good path does build.
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: Self.addedFile(path: "ok.txt", text: "hello\n"), within: 1..<2) != nil)
    }

    @Test func refusesFilesThatCantBePatchedFaithfully() {
        let good = Self.addedFile(path: "a.txt", text: "hello\n")
        func variant(binary: Bool = false, submodule: Bool = false, utf8: Bool = true) -> LeoFileDiff {
            LeoFileDiff(
                path: good.path, oldPath: nil, status: .added, similarity: nil, oldMode: nil, newMode: "100644",
                isBinary: binary, isSubmodule: submodule, hunks: good.hunks, isValidUTF8: utf8, oldBlob: nil, newBlob: nil)
        }
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: variant(binary: true), within: 1..<2) == nil)
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: variant(submodule: true), within: 1..<2) == nil)
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: variant(utf8: false), within: 1..<2) == nil)
        #expect(LeoPatchBuilder.stagePatch(indexToWorktree: variant(), within: 50..<60) == nil)
    }

    /// What the app synthesises for an untracked file.
    static func addedFile(path: String, text: String, mode: String? = "100644") -> LeoFileDiff {
        let hunks = (try? Self.hunks("", text)) ?? []
        return LeoFileDiff(
            path: path, oldPath: nil, status: .added, similarity: nil, oldMode: nil, newMode: mode, isBinary: false,
            isSubmodule: false, hunks: hunks, isValidUTF8: true, oldBlob: nil, newBlob: nil)
    }
}

#if os(macOS)
import Foundation

// MARK: Round trips through real `git apply`

private let gitInstalled: ConditionTrait = .enabled(if: LeoTestProcessRunner.gitIsInstalled)

extension LeoPatchBuilderTests {
    typealias Repo = LeoGitWorkspaceIntegrationTests.Repo

    static func apply(_ patch: Data, in repo: Repo, _ flags: [String]) async throws -> LeoCommandResult {
        try await repo.runner.run(
            LeoCommand(
                argv: ["git", "apply"] + flags + ["--recount", "-"], directory: repo.root.path, stdin: patch,
                timeout: LeoCommandTimeout.read, outputLimit: LeoCommandOutputLimit.diff))
    }

    /// `git apply --check` and then the real apply, both with the flags the workspace uses.
    static func check(_ patch: Data, in repo: Repo, reverse: Bool = false, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let flags = ["--cached"] + (reverse ? ["-R"] : [])
        let checked = try await apply(patch, in: repo, ["--check"] + flags)
        #expect(checked.status == 0, "git apply --check: \(checked.stderr)", sourceLocation: sourceLocation)
        let applied = try await apply(patch, in: repo, flags)
        #expect(applied.status == 0, "git apply: \(applied.stderr)", sourceLocation: sourceLocation)
    }

    static func text(_ patch: Data) -> String { String(bytes: patch, encoding: .utf8) ?? "" }

    static func indexText(_ path: String, in repo: Repo) async throws -> String {
        try await repo.git("show", ":\(path)")
    }

    static func diff(_ repo: Repo, _ arguments: String...) async throws -> LeoFileDiff {
        let output = try await repo.gitArguments(["diff", "-M", "--no-ext-diff", "-U3"] + arguments)
        return try #require(try LeoUnifiedDiffParser.parse(Data(output.utf8)).first)
    }

    @Test(gitInstalled) func stageOneOfThreeHunksChecksCached() async throws {
        let repo = try await Repo.make()
        let base = Self.lines(1...60)
        try repo.write("f.txt", base)
        try await repo.commitAll("base")
        // Hunk 1 adds two lines, hunk 2 replaces one, hunk 3 deletes one: starts drift between hunks.
        var edited = Self.lines(1...60, replacing: [5: "five\nfive and a half\nfive and three quarters"])
        edited = edited.replacingOccurrences(of: "line 30\n", with: "thirty\n")
        edited = edited.replacingOccurrences(of: "line 55\n", with: "")
        try repo.write("f.txt", edited)

        let file = try await Self.diff(repo, "--", "f.txt")
        #expect(file.hunks.count == 3)
        let third = file.hunks[2]
        let patch = try #require(
            LeoPatchBuilder.stagePatch(indexToWorktree: file, within: LeoPatchBuilder.changedRange(of: third, side: .new)))

        let parsed = try #require(try LeoUnifiedDiffParser.parse(patch).first)
        #expect(parsed.path == "f.txt")
        #expect(parsed.hunks.count == 1)
        // Skipping the earlier hunks must not leave their line-count drift in the new-side start.
        #expect(parsed.hunks[0].newStart == parsed.hunks[0].oldStart)

        try await Self.check(patch, in: repo)
        #expect(try await Self.indexText("f.txt", in: repo) == base.replacingOccurrences(of: "line 55\n", with: ""))
        // Only that hunk went in: the other two are still unstaged.
        let remaining = try await Self.diff(repo, "--", "f.txt")
        #expect(remaining.hunks.count == 2)
    }

    @Test(gitInstalled) func everyHunkOfAFileStagesOnItsOwn() async throws {
        let repo = try await Repo.make()
        let base = Self.lines(1...60)
        try repo.write("f.txt", base)
        try await repo.commitAll("base")
        try repo.write("f.txt", Self.lines(1...60, replacing: [5: "five", 30: "thirty", 55: "fifty-five"]))
        let file = try await Self.diff(repo, "--", "f.txt")
        for hunk in file.hunks {
            let patch = try #require(
                LeoPatchBuilder.stagePatch(indexToWorktree: file, within: LeoPatchBuilder.changedRange(of: hunk, side: .new)))
            let checked = try await Self.apply(patch, in: repo, ["--check", "--cached"])
            #expect(checked.status == 0, "\(checked.stderr)")
            #expect(try LeoUnifiedDiffParser.parse(patch).first?.hunks.count == 1)
        }
    }

    /// The H→W hunks are what the UI shows; Stage selects from I→W and Unstage from H→I, which can
    /// group the same lines differently. Only the shown hunk's own changes may move.
    @Test(gitInstalled) func stageTakesOnlyTheShownHunkOutOfALargerIndexHunk() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", Self.lines(1...30))
        try await repo.commitAll("base")
        try repo.write("f.txt", Self.lines(1...30, replacing: [15: "X"]))
        try await repo.git("add", "f.txt")
        try repo.write("f.txt", Self.lines(1...30, replacing: [10: "ten", 20: "twenty"]))

        let shown = try await Self.diff(repo, "HEAD", "--", "f.txt")
        let fromIndex = try await Self.diff(repo, "--", "f.txt")
        #expect(shown.hunks.count == 2)
        #expect(fromIndex.hunks.count == 1)

        let patch = try #require(
            LeoPatchBuilder.stagePatch(
                indexToWorktree: fromIndex, within: LeoPatchBuilder.changedRange(of: shown.hunks[0], side: .new)))
        try await Self.check(patch, in: repo)
        #expect(try await Self.indexText("f.txt", in: repo) == Self.lines(1...30, replacing: [10: "ten", 15: "X"]))
    }

    @Test(gitInstalled) func unstageTakesOnlyTheShownHunkOutOfALargerIndexHunk() async throws {
        let repo = try await Repo.make()
        let base = Self.lines(1...30)
        try repo.write("f.txt", base)
        try await repo.commitAll("base")
        let staged = Self.lines(1...30, replacing: [10: "ten", 15: "X", 20: "twenty"])
        try repo.write("f.txt", staged)
        try await repo.git("add", "f.txt")
        try repo.write("f.txt", Self.lines(1...30, replacing: [10: "ten", 20: "twenty"]))

        let shown = try await Self.diff(repo, "HEAD", "--", "f.txt")
        #expect(shown.hunks.count == 2)
        #expect(try Self.hunks(base, staged).count == 1)

        let patch = try #require(
            LeoPatchBuilder.unstagePatch(
                path: "f.txt", head: base, index: staged,
                within: LeoPatchBuilder.changedRange(of: shown.hunks[0], side: .old)))
        try await Self.check(patch, in: repo, reverse: true)
        #expect(try await Self.indexText("f.txt", in: repo) == Self.lines(1...30, replacing: [15: "X", 20: "twenty"]))
    }

    @Test(gitInstalled) func stagePlacesADeletionByItsGapAndKeepsItsNeighboursOut() async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", Self.lines(1...30))
        try await repo.commitAll("base")
        // Index drops line 14; the worktree restores it and drops lines 11 and 18 instead.
        try repo.write("f.txt", Self.lines(1...30).replacingOccurrences(of: "line 14\n", with: ""))
        try await repo.git("add", "f.txt")
        let edited = Self.lines(1...30).replacingOccurrences(of: "line 11\n", with: "")
            .replacingOccurrences(of: "line 18\n", with: "")
        try repo.write("f.txt", edited)

        let shown = try await Self.diff(repo, "HEAD", "--", "f.txt")
        let fromIndex = try await Self.diff(repo, "--", "f.txt")
        #expect(shown.hunks.count == 1)  // lines 11 and 18 are 6 apart: one hunk, so take the first deletion only
        let first = try #require(shown.hunks.first)
        let firstOnly = first.lines.filter { $0.kind != .removed || $0.text != "line 18" }
        let narrowed = LeoHunk(
            oldStart: first.oldStart, oldCount: first.oldCount - 1, newStart: first.newStart, newCount: first.newCount,
            symbol: "", lines: firstOnly)
        let patch = try #require(
            LeoPatchBuilder.stagePatch(
                indexToWorktree: fromIndex, within: LeoPatchBuilder.changedRange(of: narrowed, side: .new)))
        try await Self.check(patch, in: repo)
        #expect(try await Self.indexText("f.txt", in: repo) == Self.lines(1...30).replacingOccurrences(of: "line 11\n", with: "")
            .replacingOccurrences(of: "line 14\n", with: ""))
    }

    static func stagedEntries(_ repo: Repo) async throws -> String { try await repo.git("ls-files", "-s") }

    @Test(gitInstalled, arguments: [("100755", false), ("120000", true)])
    func unstagingAGitRmKeepsTheModeAndKind(mode: String, isSymlink: Bool) async throws {
        let repo = try await Repo.make()
        let content = isSymlink ? "target.txt" : "#!/bin/sh\necho hi\n"
        let url = repo.root.appendingPathComponent("entry")
        if isSymlink {
            try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: content)
        } else {
            try repo.write("entry", content)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        try await repo.commitAll("base")
        let before = try await Self.stagedEntries(repo)
        #expect(before.hasPrefix(mode))

        try await repo.git("rm", "-q", "entry")
        #expect(try await Self.stagedEntries(repo).isEmpty)
        let patch = try #require(LeoPatchBuilder.unstagePatch(path: "entry", head: content, index: nil, mode: mode, within: 1..<(content.split(separator: "\n").count + 1)))
        try await Self.check(patch, in: repo, reverse: true)
        let after = try await Self.stagedEntries(repo)
        #expect(after == before, "before \(before) after \(after)")
    }

    @Test(gitInstalled) func stagingAnExecutableNewFileKeepsItsMode() async throws {
        let repo = try await Repo.make()
        let text = "#!/bin/sh\ntrue\n"
        try repo.write("run.sh", text)
        let patch = try #require(
            LeoPatchBuilder.stagePatch(indexToWorktree: Self.addedFile(path: "run.sh", text: text, mode: "100755"), within: 1..<3))
        try await Self.check(patch, in: repo)
        #expect(try await Self.stagedEntries(repo).hasPrefix("100755"))
    }

    @Test(gitInstalled) func unstagePatchReverseChecks() async throws {
        let repo = try await Repo.make()
        let base = Self.lines(1...60)
        try repo.write("f.txt", base)
        try await repo.commitAll("base")
        let staged = Self.lines(1...60, replacing: [5: "five\nextra", 30: "thirty", 55: "fifty-five"])
        try repo.write("f.txt", staged)
        try await repo.git("add", "f.txt")
        // Unstaged edits above the hunk shift its working-tree position, not its HEAD one.
        try repo.write("f.txt", "top\n" + staged)

        let headToIndex = try Self.hunks(base, staged)
        #expect(headToIndex.count == 3)
        let shown = LeoPatchBuilder.changedRange(of: headToIndex[1], side: .old)
        let patch = try #require(LeoPatchBuilder.unstagePatch(path: "f.txt", head: base, index: staged, within: shown))
        #expect(try LeoUnifiedDiffParser.parse(patch).first?.hunks.count == 1)

        try await Self.check(patch, in: repo, reverse: true)
        #expect(try await Self.indexText("f.txt", in: repo) == Self.lines(1...60, replacing: [5: "five\nextra", 55: "fifty-five"]))
    }

    @Test(gitInstalled) func renamedFileUsesNewPath() async throws {
        let repo = try await Repo.make()
        let base = Self.lines(1...30)
        try repo.write("old name.txt", base)
        try await repo.commitAll("base")
        try await repo.git("mv", "old name.txt", "new name.txt")
        let edited = Self.lines(1...30, replacing: [15: "fifteen"])
        try repo.write("new name.txt", edited)

        let file = try await Self.diff(repo, "HEAD", "--")
        #expect(file.status == .renamed)
        #expect(file.oldPath == "old name.txt")
        let patch = try #require(
            LeoPatchBuilder.stagePatch(
                indexToWorktree: file, within: LeoPatchBuilder.changedRange(of: file.hunks[0], side: .new)))
        let text = Self.text(patch)
        #expect(!text.contains("old name.txt"))
        #expect(text.contains("b/new name.txt"))
        try await Self.check(patch, in: repo)
        #expect(try await Self.indexText("new name.txt", in: repo) == edited)

        // Unstaging the content change of the renamed file names only the new path as well.
        let unstage = try #require(
            LeoPatchBuilder.unstagePatch(path: "new name.txt", oldPath: "old name.txt", head: base, index: edited, within: 15..<16))
        #expect(!Self.text(unstage).contains("old name.txt"))
        try await Self.check(unstage, in: repo, reverse: true)
        #expect(try await Self.indexText("new name.txt", in: repo) == base)
    }

    @Test(gitInstalled, arguments: [
        ("a\nb\nc", "a\nb\nc\nd"),  // a line appended after a last line that had no newline
        ("a\nb\nc\n", "a\nb\nc"),  // the final newline dropped
        ("a\nb\nc", "a\nb\nC"),  // last line edited, still no newline
        ("a\nb\nc", "a\nb\nc\n"),  // only the newline added
    ])
    func noNewlineAtEOFRoundTrips(base: String, edited: String) async throws {
        let repo = try await Repo.make()
        try repo.write("f.txt", base)
        try await repo.commitAll("base")
        try repo.write("f.txt", edited)
        let file = try await Self.diff(repo, "--", "f.txt")
        let patch = try #require(
            LeoPatchBuilder.stagePatch(
                indexToWorktree: file, within: LeoPatchBuilder.changedRange(of: file.hunks[0], side: .new)))
        try await Self.check(patch, in: repo)
        #expect(try await Self.indexText("f.txt", in: repo) == edited)

        // And back out again, from the two blob texts.
        let unstage = try #require(
            LeoPatchBuilder.unstagePatch(
                path: "f.txt", head: base, index: edited, within: LeoPatchBuilder.changedRange(of: file.hunks[0], side: .old)))
        try await Self.check(unstage, in: repo, reverse: true)
        #expect(try await Self.indexText("f.txt", in: repo) == base)
    }

    @Test(gitInstalled) func crlfRoundTrips() async throws {
        let repo = try await Repo.make()
        let base = Self.lines(1...50, eol: "\r\n")
        try repo.write("f.txt", base)
        try await repo.commitAll("base")
        let edited = Self.lines(1...50, eol: "\r\n", replacing: [5: "five", 40: "forty"])
        try repo.write("f.txt", edited)
        let file = try await Self.diff(repo, "--", "f.txt")
        #expect(file.hunks.count == 2)
        let patch = try #require(
            LeoPatchBuilder.stagePatch(
                indexToWorktree: file, within: LeoPatchBuilder.changedRange(of: file.hunks[1], side: .new)))
        try await Self.check(patch, in: repo)
        #expect(try await Self.indexText("f.txt", in: repo) == Self.lines(1...50, eol: "\r\n", replacing: [40: "forty"]))

        let unstage = try #require(
            LeoPatchBuilder.unstagePatch(
                path: "f.txt", head: base, index: Self.lines(1...50, eol: "\r\n", replacing: [40: "forty"]), within: 40..<41))
        try await Self.check(unstage, in: repo, reverse: true)
        #expect(try await Self.indexText("f.txt", in: repo) == base)
    }

    @Test(gitInstalled) func newFileOnUnbornIndex() async throws {
        let repo = try await Repo.make()
        let text = "first\nsecond\nthird"
        try repo.write("brand new.txt", text)
        let file = Self.addedFile(path: "brand new.txt", text: text)
        let patch = try #require(LeoPatchBuilder.stagePatch(indexToWorktree: file, within: 1..<4))
        #expect(Self.text(patch).contains("new file mode 100644"))
        try await Self.check(patch, in: repo)
        #expect(try await Self.indexText("brand new.txt", in: repo) == text)

        // Unstaging an added file removes it from the index again, leaving the working file.
        let unstage = try #require(LeoPatchBuilder.unstagePatch(path: "brand new.txt", head: nil, index: text, mode: "100644", within: 0..<0))
        try await Self.check(unstage, in: repo, reverse: true)
        #expect(try await repo.git("ls-files", "--cached").isEmpty)
        #expect(try repo.read("brand new.txt") == text)
    }

    @Test(gitInstalled) func deletedFileStagesAndUnstages() async throws {
        let repo = try await Repo.make()
        try repo.write("gone.txt", "one\ntwo\n")
        try await repo.commitAll("base")
        try FileManager.default.removeItem(at: repo.root.appendingPathComponent("gone.txt"))
        let file = try await Self.diff(repo, "--", "gone.txt")
        #expect(file.status == .deleted)
        let patch = try #require(LeoPatchBuilder.stagePatch(indexToWorktree: file, within: 0..<0))
        try await Self.check(patch, in: repo)
        #expect(try await repo.git("ls-files", "--cached").isEmpty)

        let unstage = try #require(LeoPatchBuilder.unstagePatch(path: "gone.txt", head: "one\ntwo\n", index: nil, mode: "100644", within: 1..<3))
        try await Self.check(unstage, in: repo, reverse: true)
        #expect(try await Self.indexText("gone.txt", in: repo) == "one\ntwo\n")
    }

    /// `LeoUnifiedDiffParser` leaves the quotes and `b/` on a name that git both quotes and
    /// space-pads with a TAB (`+++ "b/s d/\303\251.txt"<TAB>`), so the diff is re-pathed here: the
    /// builder is what's under test, and it is handed the name the file really has.
    static func repathed(_ file: LeoFileDiff, _ name: String) -> LeoFileDiff {
        LeoFileDiff(
            path: name, oldPath: file.oldPath, status: file.status, similarity: file.similarity, oldMode: file.oldMode,
            newMode: file.newMode, isBinary: file.isBinary, isSubmodule: file.isSubmodule, hunks: file.hunks,
            isValidUTF8: file.isValidUTF8, oldBlob: file.oldBlob, newBlob: file.newBlob)
    }

    @Test(gitInstalled, arguments: ["we ird \"quoted\" é.txt", "tab\there.txt", "sub dir/ünï.txt", "plain space.txt", "back\\slash.txt"])
    func unusualPathsRoundTrip(name: String) async throws {
        let repo = try await Repo.make()
        let base = Self.lines(1...20)
        try FileManager.default.createDirectory(
            at: repo.root.appendingPathComponent((name as NSString).deletingLastPathComponent), withIntermediateDirectories: true)
        try repo.write(name, base)
        try await repo.commitAll("base")
        let edited = Self.lines(1...20, replacing: [10: "ten"])
        try repo.write(name, edited)
        let file = Self.repathed(try await Self.diff(repo, "--", name), name)
        let patch = try #require(
            LeoPatchBuilder.stagePatch(
                indexToWorktree: file, within: LeoPatchBuilder.changedRange(of: file.hunks[0], side: .new)))
        try await Self.check(patch, in: repo)
        #expect(try await Self.indexText(name, in: repo) == edited)
        let unstage = try #require(LeoPatchBuilder.unstagePatch(path: name, head: base, index: edited, within: 10..<11))
        try await Self.check(unstage, in: repo, reverse: true)
        #expect(try await Self.indexText(name, in: repo) == base)
    }
}
#endif
