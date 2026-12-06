import Foundation
import Testing

@testable import Ghostty

struct LeoExecutableLookupTests {
    static func lookup(
        installed: Set<String>, path: String = "/usr/bin:/bin", commandLineTools: Bool = true
    ) -> LeoExecutableLookup {
        LeoExecutableLookup(
            isExecutable: { installed.contains($0) }, path: path, hasCommandLineTools: { commandLineTools })
    }

    @Test func homebrewIsSearchedBeforeTheInheritedPath() {
        let lookup = Self.lookup(installed: ["/opt/homebrew/bin/git", "/usr/bin/git"])
        #expect(lookup.resolve("git")?.path == "/opt/homebrew/bin/git")
    }

    @Test func theInheritedPathIsSearchedInOrder() {
        let lookup = Self.lookup(installed: ["/custom/bin/rg", "/other/bin/rg"], path: "/custom/bin:/other/bin")
        #expect(lookup.resolve("rg")?.path == "/custom/bin/rg")
    }

    @Test func usrBinGitIsRefusedWithoutCommandLineTools() {
        let without = Self.lookup(installed: ["/usr/bin/git"], commandLineTools: false)
        #expect(without.resolve("git") == nil, "launching the shim would pop the system install dialog")
        let with = Self.lookup(installed: ["/usr/bin/git"], commandLineTools: true)
        #expect(with.resolve("git")?.path == "/usr/bin/git")
    }

    @Test func aRealGitLaterInThePathBeatsTheRefusedShim() {
        let lookup = Self.lookup(installed: ["/usr/bin/git", "/nix/bin/git"], path: "/usr/bin:/nix/bin", commandLineTools: false)
        #expect(lookup.resolve("git")?.path == "/nix/bin/git")
    }

    @Test func commandLineToolsAreOnlyAskedWhenTheShimIsTheCandidate() {
        let asked = LockedCounter()
        let lookup = LeoExecutableLookup(
            isExecutable: { $0 == "/opt/homebrew/bin/git" }, path: "/usr/bin",
            hasCommandLineTools: { asked.increment(); return true })
        #expect(lookup.resolve("git") != nil)
        #expect(asked.value == 0)
    }

    @Test(arguments: ["", "../git", "/usr/bin/git", "a/b"])
    func aToolNameIsABareNameOnly(tool: String) {
        let lookup = Self.lookup(installed: ["/usr/bin/git", "/opt/homebrew/bin/git"])
        #expect(lookup.resolve(tool) == nil)
    }

    @Test func missingToolResolvesToNil() {
        #expect(Self.lookup(installed: []).resolve("rg") == nil)
    }

    @Test func relativePathEntriesAreIgnored() {
        let lookup = Self.lookup(installed: ["./bin/rg", "bin/rg"], path: "./bin:bin:")
        #expect(lookup.resolve("rg") == nil)
        #expect(lookup.searchDirectories == LeoExecutableLookup.homebrewDirectories)
    }

    @Test func launchPathExtendsTheInheritedPathWithoutDuplicates() {
        let lookup = Self.lookup(installed: [], path: "/usr/bin:/opt/homebrew/bin:/bin")
        #expect(lookup.launchPath == "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin")
    }
}

final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
