import Foundation
import Testing

@testable import LeoKit

struct LeoGitCommandTests {
    static let git = LeoGitCommand(directory: "/repo")
    static let hostileNames = [
        "-rf", "--force", "$(touch pwned)", "a\"b", "a'b", "new\nline", ":(top)x", "*", "sp ace", "back\\slash",
        "tab\there", "ünï",
    ]

    struct Sample: CustomTestStringConvertible, Sendable {
        let name: String
        let command: LeoCommand
        let isReadOnly: Bool
        var testDescription: String { name }
    }

    /// One sample of every builder, with the read-only/mutation split the plan fixes.
    static let samples: [Sample] = [
        Sample(name: "version", command: git.version(), isReadOnly: true),
        Sample(name: "status", command: git.status(), isReadOnly: true),
        Sample(name: "diff", command: git.diff(rev: "HEAD", paths: ["a"], ignoreWhitespace: true)!, isReadOnly: true),
        Sample(name: "diff-worktree", command: git.diff(rev: nil, paths: [], ignoreWhitespace: false)!, isReadOnly: true),
        Sample(name: "numstat", command: git.numstat(rev: "HEAD")!, isReadOnly: true),
        Sample(name: "show", command: git.show(commit: "abc123")!, isReadOnly: true),
        Sample(name: "lsTree", command: git.lsTree(rev: "HEAD", path: "a")!, isReadOnly: true),
        Sample(name: "lsFilesStaged", command: git.lsFilesStaged(path: "a"), isReadOnly: true),
        Sample(name: "catFileBlob", command: git.catFileBlob(oid: String(repeating: "a", count: 40))!, isReadOnly: true),
        Sample(name: "mergeBase", command: git.mergeBase("HEAD", "main")!, isReadOnly: true),
        Sample(name: "showToplevel", command: git.showToplevel(), isReadOnly: true),
        Sample(name: "verify", command: git.verify("main")!, isReadOnly: true),
        Sample(name: "listFiles", command: git.listFiles(), isReadOnly: true),
        Sample(name: "blame", command: git.blame(path: "a", lines: 1...3, rev: "HEAD")!, isReadOnly: true),
        Sample(name: "log", command: git.log(range: "abc..HEAD", limit: 500)!, isReadOnly: true),
        Sample(name: "symbolicRef", command: git.symbolicRef("refs/remotes/origin/HEAD")!, isReadOnly: true),
        Sample(name: "localBranches", command: git.localBranches(), isReadOnly: true),
        Sample(name: "emptyTree", command: git.emptyTreeHash(), isReadOnly: true),
        Sample(name: "apply", command: git.apply(patch: Data("p".utf8), cached: true, reverse: false), isReadOnly: false),
        Sample(name: "applyReverse", command: git.apply(patch: Data("p".utf8), cached: true, reverse: true), isReadOnly: false),
        Sample(name: "add", command: git.add(paths: ["a"]), isReadOnly: false),
        Sample(name: "restoreStaged", command: git.restoreStaged(paths: ["a"]), isReadOnly: false),
        Sample(name: "restoreToHead", command: git.restoreToHead(paths: ["a"]), isReadOnly: false),
        Sample(name: "removeFromIndex", command: git.removeFromIndex(paths: ["a"]), isReadOnly: false),
        Sample(name: "commit", command: git.commit(message: "hi"), isReadOnly: false),
    ]

    @Test(arguments: samples)
    func everyCommandStartsWithTheFixedPrefix(sample: Sample) {
        #expect(Array(sample.command.argv.prefix(LeoGitCommand.prefix.count)) == LeoGitCommand.prefix)
        #expect(sample.command.argv.first == "git")
        #expect(sample.command.invalidReason == nil)
        #expect(sample.command.directory == "/repo")
    }

    @Test func thePrefixPinsEveryUserConfigThatChangesParsedOutput() {
        let prefix = LeoGitCommand.prefix.joined(separator: " ")
        for setting in ["--no-pager", "color.ui=false", "core.quotepath=off", "diff.noprefix=false",
                        "diff.mnemonicPrefix=false", "diff.relative=false", "log.showSignature=false"] {
            #expect(prefix.contains(setting))
        }
    }

    @Test(arguments: samples)
    func readOnlyCommandsCarryNoOptionalLocksAndMutationsDont(sample: Sample) {
        #expect(sample.command.argv.contains("--no-optional-locks") == sample.isReadOnly)
        #expect(!sample.command.argv.contains { $0.hasPrefix("GIT_") }, "no environment travels in argv")
    }

    @Test func diffAndShowNeverRunExternalDiffOrTextconv() {
        for sample in Self.samples where ["diff", "numstat", "show"].contains(sample.name) {
            #expect(sample.command.argv.contains("--no-ext-diff"))
            #expect(sample.command.argv.contains("--no-textconv"))
        }
    }

    /// Every command that takes paths, with hostile names as the only paths.
    static func pathCommands(_ name: String) -> [(String, LeoCommand)] {
        [
            ("diff", git.diff(rev: "HEAD", paths: [name], ignoreWhitespace: false)!),
            ("diff-worktree", git.diff(rev: nil, paths: [name], ignoreWhitespace: true)!),
            ("numstat", git.numstat(rev: "HEAD", paths: [name])!),
            ("add", git.add(paths: [name])),
            ("restoreStaged", git.restoreStaged(paths: [name])),
            ("restoreToHead", git.restoreToHead(paths: [name])),
            ("removeFromIndex", git.removeFromIndex(paths: [name])),
            ("blame", git.blame(path: name, lines: 1...1, rev: "HEAD")!),
        ]
    }

    @Test(arguments: hostileNames)
    func pathsFollowDoubleDashVerbatim(name: String) throws {
        for (label, command) in Self.pathCommands(name) {
            let argv = command.argv
            #expect(argv.suffix(1) == [name], "\(label): the path is the last argument")
            let dashes = try #require(argv.lastIndex(of: "--"), "\(label) has no --")
            #expect(argv[dashes + 1] == name, "\(label): the path directly follows --")
            #expect(argv.contains("--literal-pathspecs"), "\(label) must not read \(name) as pathspec magic")
            #expect(argv.filter { $0 == name }.count == 1, "\(label): the path appears once")
        }
    }

    @Test(arguments: hostileNames)
    func blobLookupPathsFollowDashDashAsLiterals(name: String) throws {
        let tree = try #require(Self.git.lsTree(rev: "HEAD", path: name))
        let index = Self.git.lsFilesStaged(path: name)
        for command in [tree, index] {
            #expect(command.argv.suffix(2) == ["--", name])
            #expect(command.argv.contains("--literal-pathspecs") && command.argv.contains("-z"))
        }
    }

    @Test(arguments: ["", "abc", "A" + String(repeating: "a", count: 39), String(repeating: "a", count: 41), "--output=x"])
    func onlyAFullLowercaseHexObjectIdReachesCatFile(oid: String) {
        #expect(Self.git.catFileBlob(oid: oid) == nil)
        #expect(Self.git.catFileBlob(oid: String(repeating: "0", count: 64)) != nil)
    }

    @Test func noCommandUsesAShell() {
        for sample in Self.samples {
            #expect(!sample.command.argv.contains("sh"))
            #expect(!sample.command.argv.contains("-c") || sample.command.argv.contains("color.ui=false"))
        }
    }

    @Test(arguments: ["", "-x", "--output=/tmp/x", "a b", "a\tb", "a\nb", "a\u{0}b", "--end-of-options"])
    func revisionStartingWithDashOrWithWhitespaceIsRefused(rev: String) {
        #expect(!LeoGitCommand.isSafeRevision(rev))
        #expect(Self.git.diff(rev: rev, paths: [], ignoreWhitespace: false) == nil)
        #expect(Self.git.show(commit: rev) == nil)
        #expect(Self.git.mergeBase(rev, "HEAD") == nil)
        #expect(Self.git.mergeBase("HEAD", rev) == nil)
        #expect(Self.git.lsTree(rev: rev, path: "a") == nil)
        #expect(Self.git.verify(rev) == nil)
        #expect(Self.git.log(range: rev, limit: 1) == nil)
        #expect(Self.git.numstat(rev: rev) == nil)
        #expect(Self.git.blame(path: "a", lines: 1...1, rev: rev) == nil)
        #expect(Self.git.symbolicRef(rev) == nil)
    }

    @Test(arguments: ["HEAD", "main", "origin/main", "feature/x-y", "abc123..HEAD", "HEAD~3", "v1.0^{commit}", "refs/remotes/origin/HEAD"])
    func ordinaryRevisionsAreAccepted(rev: String) {
        #expect(LeoGitCommand.isSafeRevision(rev))
    }

    @Test func commitReadsMessageFromStdinWithWhitespaceCleanup() throws {
        let command = Self.git.commit(message: "#123 fix the thing\n\nbody")
        #expect(command.argv.suffix(3) == ["--cleanup=whitespace", "-F", "-"])
        #expect(command.stdin == Data("#123 fix the thing\n\nbody".utf8))
        #expect(command.timeout == LeoCommandTimeout.commit)
        // The message is never an argument, so shell metacharacters in it can't matter.
        #expect(!command.argv.contains { $0.contains("#123") })
    }

    @Test func applyTakesThePatchOnStdinAndHonoursDirection() {
        let patch = Data("--- a\n+++ b\n".utf8)
        let forward = Self.git.apply(patch: patch, cached: true, reverse: false)
        #expect(forward.stdin == patch)
        #expect(forward.argv.suffix(3) == ["--cached", "--recount", "-"])
        let reverse = Self.git.apply(patch: patch, cached: true, reverse: true)
        #expect(reverse.argv.contains("-R"))
        let worktree = Self.git.apply(patch: patch, cached: false, reverse: true)
        #expect(!worktree.argv.contains("--cached"))
    }

    @Test func timeoutsAndLimitsComeFromTheNamedConstants() {
        #expect(Self.git.status().timeout == LeoCommandTimeout.read)
        #expect(Self.git.status().outputLimit == LeoCommandOutputLimit.status)
        #expect(Self.git.diff(rev: "HEAD", paths: [], ignoreWhitespace: false)?.outputLimit == LeoCommandOutputLimit.diff)
        #expect(Self.git.catFileBlob(oid: String(repeating: "a", count: 40))?.outputLimit == LeoCommandOutputLimit.blob)
        #expect(Self.git.listFiles().outputLimit == LeoCommandOutputLimit.fileList)
        #expect(Self.git.commit(message: "m").timeout == LeoCommandTimeout.commit)
    }

    @Test func statusAsksForEveryUntrackedFileAndNulSeparatedRecords() {
        let argv = Self.git.status().argv
        #expect(argv.contains("--porcelain=v2"))
        #expect(argv.contains("-z"))
        #expect(argv.contains("--branch"))
        #expect(argv.contains("--untracked-files=all"))
    }

    @Test func showRequestsFirstParentDiffWithNoHeader() {
        let argv = Self.git.show(commit: "abc")!.argv
        #expect(argv.suffix(2) == ["abc", "--"])
        for flag in ["-M", "-m", "--first-parent", "--format="] { #expect(argv.contains(flag)) }
    }

    @Test func logUsesTheParsersFormatAndCapsCount() {
        let argv = Self.git.log(range: "abc..HEAD", limit: 500)!.argv
        #expect(argv.contains("--format=\(LeoGitLogParser.format)"))
        #expect(argv.contains("--max-count=500"))
        #expect(argv.contains("-z"))
    }

    @Test func blameUsesPorcelainWithAnInclusiveLineRange() {
        let argv = Self.git.blame(path: "a.swift", lines: 4...9, rev: "HEAD")!.argv
        let dash = argv.firstIndex(of: "-L")!
        #expect(argv[dash + 1] == "4,9")
        #expect(argv.contains("--porcelain"))
        #expect(argv.contains("--no-textconv"), "blame would otherwise run repository-configured textconv helpers")
    }

    @Test func hashObjectHashesFilesWithoutFiltersAndKeepsPathsAfterTheSeparator() {
        let command = Self.git.hashObject(paths: ["a.txt", "-rf", ":(top)x"])
        #expect(command.argv.suffix(6) == ["hash-object", "--no-filters", "--", "a.txt", "-rf", ":(top)x"])
        #expect(command.argv.contains("--no-optional-locks"), "a poll never takes index.lock")
    }

    @Test func emptyTreeHashesAnEmptyTreeFromStdin() {
        let command = Self.git.emptyTreeHash()
        #expect(command.argv.suffix(4) == ["hash-object", "-t", "tree", "--stdin"])
        #expect(command.stdin == Data())
    }
}
