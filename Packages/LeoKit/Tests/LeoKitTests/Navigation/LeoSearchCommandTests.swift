import Foundation
import Testing

@testable import LeoKit

struct LeoSearchCommandTests {
    static let dir = "/work"

    static func query(
        _ pattern: String = "needle", regex: Bool = false, matchCase: Bool = false, wholeWord: Bool = false,
        include: [String] = [], exclude: [String] = []
    ) -> LeoSearchQuery {
        LeoSearchQuery(
            pattern: pattern, isRegex: regex, matchCase: matchCase, wholeWord: wholeWord,
            includeGlobs: include, excludeGlobs: exclude)
    }

    // MARK: ripgrep

    @Test func ripgrepBaseFlagsMatchTheSpec() {
        let command = LeoSearchCommand.ripgrep(Self.query(), directory: Self.dir)
        #expect(command.argv == [
            "rg", "--json", "--line-number", "--column", "--max-columns", "400", "--max-filesize", "5M",
            "-F", "-i", "-e", "needle", "--", ".",
        ])
        #expect(command.directory == Self.dir)
        #expect(command.timeout == LeoCommandTimeout.search)
        #expect(command.outputLimit == LeoCommandOutputLimit.search)
        #expect(command.invalidReason == nil)
    }

    @Test(arguments: [
        (false, false, false, ["-F", "-i"]),
        (true, false, false, ["-i"]),
        (false, true, false, ["-F"]),
        (true, true, true, ["-w"]),
        (false, false, true, ["-F", "-i", "-w"]),
    ])
    func flagMatrix(regex: Bool, matchCase: Bool, wholeWord: Bool, flags: [String]) {
        let argv = LeoSearchCommand.ripgrep(Self.query(regex: regex, matchCase: matchCase, wholeWord: wholeWord), directory: Self.dir).argv
        let optional = argv.filter { ["-F", "-i", "-w"].contains($0) }
        #expect(optional == flags)
    }

    @Test func globsAreAttachedToTheirFlagSoADashGlobCannotBecomeAFlag() {
        let argv = LeoSearchCommand.ripgrep(
            Self.query(include: ["macos/**", "--files"], exclude: ["*.min.js", "-x"]), directory: Self.dir).argv
        #expect(argv.contains("--glob=macos/**"))
        #expect(argv.contains("--glob=--files"))
        #expect(argv.contains("--glob=!*.min.js"))
        #expect(argv.contains("--glob=!-x"))
        #expect(!argv.contains("--files"))
        #expect(!argv.contains("-x"))
    }

    @Test(arguments: ["-x", "--files", "--json", "-e", "--", "-", "a b", "$(touch pwned)", "new\nline", "*"])
    func patternStartingWithDashStaysAfterE(pattern: String) throws {
        let argv = LeoSearchCommand.ripgrep(Self.query(pattern), directory: Self.dir).argv
        let flag = try #require(argv.firstIndex(of: "-e"))
        #expect(argv[flag + 1] == pattern)
        #expect(argv.filter { $0 == pattern }.count >= 1)
        #expect(argv.suffix(2) == ["--", "."], "nothing follows the pattern except the root")
        #expect(argv[flag + 2] == "--")
    }

    @Test func fileListUsesNulSeparatedRipgrepFilesIncludingHiddenButNotGit() {
        let command = LeoSearchCommand.files(directory: Self.dir)
        #expect(command.argv == ["rg", "--files", "--hidden", "--glob=!.git", "-0"])
        #expect(command.outputLimit == LeoCommandOutputLimit.fileList)
    }

    // MARK: git grep

    @Test func gitGrepBaseFlagsMatchTheSpec() {
        let command = LeoSearchCommand.gitGrep(Self.query(), directory: Self.dir)
        #expect(Array(command.argv.prefix(LeoGitCommand.prefix.count)) == LeoGitCommand.prefix)
        let rest = Array(command.argv.dropFirst(LeoGitCommand.prefix.count))
        #expect(rest == ["--no-optional-locks", "grep", "-n", "--column", "-z", "-I", "-F", "-i", "-e", "needle", "--", "."])
        #expect(command.invalidReason == nil)
    }

    @Test func gitGrepOnlyMatchingAddsOAndNothingElse() {
        let plain = LeoSearchCommand.gitGrep(Self.query("x", include: ["a/**"]), directory: Self.dir).argv
        let only = LeoSearchCommand.gitGrep(Self.query("x", include: ["a/**"]), directory: Self.dir, onlyMatching: true).argv
        #expect(only.filter { !plain.contains($0) } == ["-o"])
        #expect(only.filter { $0 != "-o" } == plain)
    }

    @Test func gitGrepRegexUsesExtendedAndMatchCaseDropsI() {
        let argv = LeoSearchCommand.gitGrep(Self.query(regex: true, matchCase: true, wholeWord: true), directory: Self.dir).argv
        #expect(argv.contains("-E"))
        #expect(!argv.contains("-F"))
        #expect(!argv.contains("-i"))
        #expect(argv.contains("-w"))
    }

    @Test func gitGrepTurnsGlobsIntoExplicitPathspecs() {
        let argv = LeoSearchCommand.gitGrep(
            Self.query(include: ["macos/**", "*.swift"], exclude: ["*.min.js", "vendor/**"]), directory: Self.dir).argv
        let pathspecs = Array(argv.suffix(from: argv.firstIndex(of: "--")! + 1))
        // A glob without a slash matches at any depth in rg, so it gets `**/` to match in git.
        #expect(pathspecs == [
            ":(glob)macos/**", ":(glob)**/*.swift", ":(exclude,glob)**/*.min.js", ":(exclude,glob)vendor/**",
        ])
        #expect(!argv.contains("--literal-pathspecs"), "literal pathspecs would disable the glob magic")
    }

    @Test func gitGrepWithOnlyExcludesStillSearchesTheWholeTree() {
        let argv = LeoSearchCommand.gitGrep(Self.query(exclude: ["docs/**"]), directory: Self.dir).argv
        #expect(Array(argv.suffix(from: argv.firstIndex(of: "--")! + 1)) == [".", ":(exclude,glob)docs/**"])
    }

    @Test(arguments: ["-x", "--open-files-in-pager", "-e", "--", "a b"])
    func gitGrepPatternIsAlwaysTheArgumentAfterE(pattern: String) throws {
        let argv = LeoSearchCommand.gitGrep(Self.query(pattern, include: ["src/**"]), directory: Self.dir).argv
        let flag = try #require(argv.firstIndex(of: "-e"))
        #expect(argv[flag + 1] == pattern)
        #expect(argv[flag + 2] == "--")
    }

    @Test func aGlobThatLooksLikeMagicCannotEscapeItsPrefix() {
        // `:(top)x` as a glob is still wrapped as `:(glob)…`, so it is matched as a glob, not as magic.
        let argv = LeoSearchCommand.gitGrep(Self.query(include: [":(top)x"]), directory: Self.dir).argv
        #expect(argv.suffix(1) == [":(glob)**/:(top)x"])
    }
}
