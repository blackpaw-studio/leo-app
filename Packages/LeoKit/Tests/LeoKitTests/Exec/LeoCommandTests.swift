import Foundation
import Testing

@testable import LeoKit

struct LeoCommandTests {
    static func command(
        argv: [String] = ["git", "status"], directory: String = "/repo"
    ) -> LeoCommand {
        LeoCommand(
            argv: argv, directory: directory, stdin: nil,
            timeout: LeoCommandTimeout.read, outputLimit: LeoCommandOutputLimit.small)
    }

    @Test func validCommandHasNoInvalidReason() {
        #expect(Self.command().invalidReason == nil)
        #expect(Self.command(argv: ["rg", "--files"]).invalidReason == nil)
    }

    @Test(arguments: [
        ["git", "sta\u{0}tus"],
        ["git", "-e", "pat\u{0}tern"],
    ])
    func rejectsNULInAnyArgument(argv: [String]) {
        #expect(Self.command(argv: argv).invalidReason != nil)
    }

    @Test func rejectsNULInDirectory() {
        #expect(Self.command(directory: "/re\u{0}po").invalidReason != nil)
    }

    @Test(arguments: ["repo", "", "./repo", "~/repo"])
    func rejectsRelativeDirectory(directory: String) {
        #expect(Self.command(directory: directory).invalidReason != nil)
    }

    @Test(arguments: ["sh", "/usr/bin/git", "bash", "GIT", ""])
    func rejectsUnknownTool(tool: String) {
        #expect(Self.command(argv: [tool, "x"]).invalidReason != nil)
    }

    @Test func rejectsEmptyArgv() {
        #expect(Self.command(argv: []).invalidReason != nil)
    }

    @Test func limitsAreTheDocumentedConstants() {
        #expect(LeoCommandTimeout.read == .seconds(15))
        #expect(LeoCommandTimeout.commit == .seconds(120))
        #expect(LeoCommandTimeout.search == .seconds(30))
        #expect(LeoCommandOutputLimit.small == 1 << 20)
        #expect(LeoCommandOutputLimit.diff == 32 << 20)
    }
}
