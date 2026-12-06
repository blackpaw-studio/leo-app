import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoSSHExecCommandTests {
    /// The overview's script, copied here by hand: the one the spec approved.
    static let specScript =
        #"/bin/sh -c 'PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.cargo/bin:$HOME/.local/bin"; export PATH; cd -- "$1" || exit 125; shift; command -v -- "$1" >/dev/null || exit 127; exec "$@"' leo-exec"#
    static let controlPath = "/tmp/leo-ctl/abc.sock"
    static let hostileNames = [
        "-rf", "--force", "$(touch pwned)", "a\"b", "a'b", "new\nline", ":(top)x", "*", "sp ace", "back\\slash",
        "tab\there", "ünï", "`touch pwned`", "; touch pwned", "a\\'b",
    ]

    static var command: LeoSSHCommand {
        LeoSSHCommand(configuration: LeoHostConfiguration(name: "work", sshTarget: "evan@work"))
    }

    static func arguments(directory: String = "/srv/repo", argv: [String] = ["git", "status"]) throws -> [String] {
        try command.execArguments(controlPath: controlPath, directory: directory, argv: argv)
    }

    @Test func scriptIsByteIdenticalToSpec() throws {
        let remote = try #require(try Self.arguments().last)
        #expect(remote.hasPrefix(Self.specScript + " "))
        #expect(remote == Self.specScript + " '/srv/repo' 'git' 'status'")
    }

    @Test func reusesMuxClientFlags() throws {
        let arguments = try Self.arguments()
        #expect(arguments.first == "-T")
        for option in ["ProxyCommand=/usr/bin/false", "ClearAllForwardings=yes", "RemoteCommand=none", "ControlMaster=no",
                       "ControlPath=\(Self.controlPath)", "BatchMode=yes", "ForwardAgent=no", "PermitLocalCommand=no"] {
            #expect(arguments.contains(option), "missing \(option)")
        }
        #expect(arguments.suffix(2).first == "evan@work", "the target precedes the one remote command word")
    }

    @Test func theRemoteCommandIsExactlyOneArgument() throws {
        let arguments = try Self.arguments(directory: "/a b", argv: ["git", "-c", "x=y z"])
        #expect(arguments.suffix(2).first == "evan@work")
        #expect(arguments.last?.hasSuffix("leo-exec '/a b' 'git' '-c' 'x=y z'") == true)
    }

    @Test func nulArgumentIsRefused() {
        #expect(throws: LeoShellQuoteError.nulByte) { try Self.arguments(argv: ["git", "a\u{0}b"]) }
        #expect(throws: LeoShellQuoteError.nulByte) { try Self.arguments(directory: "/a\u{0}b") }
    }

    @Test func anInvalidControlPathIsRefused() {
        #expect(throws: LeoSSHCommandError.invalidControlPath) {
            try Self.command.execArguments(controlPath: "/tmp/has space", directory: "/", argv: ["git"])
        }
    }

    // MARK: Round trip through real login shells

    /// What sshd does with the remote string: `<login shell> -c <string>`.
    struct ShellRun {
        let status: Int32
        let stdout: Data
        let words: [String]
    }

    static func runThroughShell(_ shell: String, remote: String, stubDirectory: URL, home: URL) throws -> ShellRun {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-c", remote]
        process.environment = ["PATH": "\(stubDirectory.path):/usr/bin:/bin", "HOME": home.path]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let words = data.split(separator: 0, omittingEmptySubsequences: false).dropLast()
            .map { String(bytes: $0, encoding: .utf8) ?? "" }
        return ShellRun(status: process.terminationStatus, stdout: data, words: words)
    }

    /// A `git` stub that prints its working directory, then its arguments, NUL separated.
    static func makeStub(in directory: URL) throws {
        let stub = directory.appendingPathComponent("git")
        try "#!/bin/sh\nprintf '%s\\0' \"$(pwd -P)\" \"$@\"\n".write(to: stub, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
    }

    @Test(arguments: ["/bin/sh", "/bin/bash", "/bin/zsh"])
    func hostileArgumentsRoundTripThroughLoginShells(shell: String) throws {
        try #require(FileManager.default.isExecutableFile(atPath: shell), "\(shell) is not installed")
        let root = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let stubs = root.appendingPathComponent("stubs")
        let home = root.appendingPathComponent("home")
        let work = root.appendingPathComponent("d $(x) 'q\"")
        for directory in [stubs, home, work] { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        try Self.makeStub(in: stubs)

        let arguments = try Self.arguments(directory: work.path, argv: ["git", "-c", "alias.x=!echo hi"] + Self.hostileNames)
        let run = try Self.runThroughShell(shell, remote: try #require(arguments.last), stubDirectory: stubs, home: home)

        #expect(run.status == 0)
        #expect(run.words == [LeoExecTestSupport.realPath(work), "-c", "alias.x=!echo hi"] + Self.hostileNames)
        let leaked = (FileManager.default.enumerator(atPath: root.path)?.allObjects as? [String] ?? []).filter { $0.hasSuffix("pwned") }
        #expect(leaked.isEmpty, "nothing was interpreted as shell text")
    }

    @Test(arguments: ["/bin/sh", "/bin/bash", "/bin/zsh"])
    func aMissingDirectoryExits125AndAMissingToolExits127(shell: String) throws {
        try #require(FileManager.default.isExecutableFile(atPath: shell), "\(shell) is not installed")
        let root = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let stubs = root.appendingPathComponent("stubs")
        try FileManager.default.createDirectory(at: stubs, withIntermediateDirectories: true)
        try Self.makeStub(in: stubs)

        let noDirectory = try Self.arguments(directory: root.appendingPathComponent("missing").path, argv: ["git"])
        #expect(try Self.runThroughShell(shell, remote: try #require(noDirectory.last), stubDirectory: stubs, home: root).status == 125)

        let noTool = try Self.arguments(directory: root.path, argv: ["leo-no-such-tool-xyz"])
        #expect(try Self.runThroughShell(shell, remote: try #require(noTool.last), stubDirectory: stubs, home: root).status == 127)
    }
}
