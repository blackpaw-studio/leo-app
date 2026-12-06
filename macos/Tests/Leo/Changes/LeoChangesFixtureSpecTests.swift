#if DEBUG
import Testing

@testable import Ghostty
@testable import LeoKit

/// `LEO_CHANGES_FIXTURE`'s value: an absolute repo path and optional state after a `?`.
struct LeoChangesFixtureSpecTests {
    @Test func aBarePathOpensTheChangesNavigatorOnAllChanges() throws {
        let spec = try #require(LeoChangesFixtureSpec("/tmp/repo"))

        #expect(spec.repo == "/tmp/repo")
        #expect(spec.scope == .allChanges)
        #expect(spec.mode == .changes)
        #expect(!spec.opensTab)
        #expect(spec.selectedPath == nil)
        #expect(spec.menu == nil)
    }

    @Test func optionsSetTheScopeModeTabSelectionAndMenu() throws {
        let spec = try #require(
            LeoChangesFixtureSpec("/tmp/repo?scope=commit:abc123&mode=files&tab=1&select=macos/A.swift&menu=commit"))

        #expect(spec.scope == .commit("abc123"))
        #expect(spec.mode == .files)
        #expect(spec.opensTab)
        #expect(spec.selectedPath == "macos/A.swift")
        #expect(spec.menu == .commit)
    }

    @Test func uncommittedScopeAndCompareMenu() throws {
        let spec = try #require(LeoChangesFixtureSpec("/tmp/repo?scope=uncommitted&menu=compare"))

        #expect(spec.scope == .uncommitted)
        #expect(spec.menu == .compare)
    }

    @Test(arguments: [nil, "", "relative/repo", "?scope=all"])
    func aMissingOrRelativePathIsIgnored(value: String?) {
        #expect(LeoChangesFixtureSpec(value) == nil)
    }

    @Test func commentsOptionAsksForASeededReview() throws {
        #expect(try #require(LeoChangesFixtureSpec("/tmp/repo?comments=1")).showsComments)
        #expect(try !#require(LeoChangesFixtureSpec("/tmp/repo")).showsComments)
        #expect(try !#require(LeoChangesFixtureSpec("/tmp/repo?comments=0")).showsComments)
    }

    @Test func offlineAndLoadingOptionsAskForTheEdgeStates() throws {
        let spec = try #require(LeoChangesFixtureSpec("/tmp/repo?offline=4&loading=2.5"))

        #expect(spec.offlineCacheMinutes == 4)
        #expect(spec.loadingDelaySeconds == 2.5)
        let plain = try #require(LeoChangesFixtureSpec("/tmp/repo"))
        #expect(plain.offlineCacheMinutes == nil)
        #expect(plain.loadingDelaySeconds == nil)
    }

    @Test func unknownOrMalformedOptionsAreIgnoredNotFatal() throws {
        let spec = try #require(LeoChangesFixtureSpec("/tmp/repo?scope=bogus&nope=1&menu=none&tab&commit:"))

        #expect(spec.scope == .allChanges)
        #expect(spec.menu == nil)
        #expect(!spec.opensTab)
    }
}
#endif
