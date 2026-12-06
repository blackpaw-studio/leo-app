import Testing

@testable import LeoKit

struct LeoGitVersionTests {
    @Test func parsesAppleAndVendorSuffixes() {
        #expect(LeoGitVersion.parse("git version 2.39.5 (Apple Git-154)") == .init(2, 39, 5))
        #expect(LeoGitVersion.parse("git version 2.47.0.windows.1\n") == .init(2, 47, 0))
        #expect(LeoGitVersion.parse("git version 2.23.0") == .init(2, 23, 0))
        #expect(LeoGitVersion.parse("git version 2.23") == .init(2, 23, 0))
    }

    @Test(arguments: ["", "git", "git version", "git version x.y", "fatal: not a git repository", "2"])
    func garbageIsNil(text: String) {
        #expect(LeoGitVersion.parse(text) == nil)
    }

    @Test func supportsTwentyThreeAndLater() {
        #expect(LeoGitVersion(2, 23, 0).isSupported)
        #expect(LeoGitVersion(2, 47, 1).isSupported)
        #expect(LeoGitVersion(3, 0, 0).isSupported)
        #expect(!LeoGitVersion(2, 22, 9).isSupported)
        #expect(!LeoGitVersion(1, 99, 0).isSupported)
    }

    @Test func comparesNumerically() {
        #expect(LeoGitVersion(2, 9, 0) < LeoGitVersion(2, 10, 0))
        #expect(LeoGitVersion(2, 23, 1) > LeoGitVersion(2, 23, 0))
    }

    @Test(arguments: LeoGitFixtures.versions())
    func capturedVersionOutputParses(version: String) throws {
        let text = String(decoding: try LeoGitFixtures.data(version, "version"), as: UTF8.self)
        #expect(LeoGitVersion.parse(text)?.isSupported == true)
    }
}
