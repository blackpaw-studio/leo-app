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

    // MARK: The stream script, under a session leader as sshd starts it

    /// The stream script run the way sshd runs it: `/bin/sh -c <remote>` as the leader of a new
    /// session (sshd calls setsid for a session without a pty), with stdin a pipe the test holds.
    /// Never run it outside its own session: it signals its whole process group.
    final class SessionRun: @unchecked Sendable {
        let process = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        /// Not `waitUntilExit()`: a test that awaits between launch and `finish` can call it on a
        /// thread where it never returns (see `LeoProcessExit`).
        private let exit: LeoProcessExit

        init(remote: String, stubDirectory: URL, home: URL) throws {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            process.arguments = ["-e", "use POSIX qw(setsid); setsid() or die; exec @ARGV or die", "/bin/sh", "-c", remote]
            process.environment = ["PATH": "\(stubDirectory.path):/usr/bin:/bin", "HOME": home.path]
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            exit = LeoProcessExit(watching: process)
            try process.run()
        }

        /// What ssh closing the channel looks like to the remote side.
        func closeStdin() { try? stdin.fileHandleForWriting.close() }

        /// The exit status (-1 if the script never exited) and the NUL-separated words it printed.
        func finish() -> (status: Int32, words: [String]) {
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            let exited = exit.wait()
            closeStdin()
            let words = data.split(separator: 0, omittingEmptySubsequences: false).dropLast().map { String(bytes: $0, encoding: .utf8) ?? "" }
            guard exited else {
                Issue.record("the stream script never exited")
                return (-1, words)
            }
            return (process.terminationStatus, words)
        }
    }

    static func streamArguments(directory: String, argv: [String]) throws -> [String] {
        try command.execArguments(controlPath: controlPath, directory: directory, argv: argv, stopsWhenStdinCloses: true)
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/perl")))
    func theStreamScriptPassesArgumentsStatusAndExitCodesThrough() throws {
        let root = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let stubs = root.appendingPathComponent("stubs")
        let work = root.appendingPathComponent("w $(x)")
        for directory in [stubs, work] { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        try Self.makeStub(in: stubs)

        let run = try SessionRun(
            remote: try #require(try Self.streamArguments(directory: work.path, argv: ["git"] + Self.hostileNames).last),
            stubDirectory: stubs, home: root)
        let outcome = run.finish()
        #expect(outcome.status == 0)
        #expect(outcome.words == [LeoExecTestSupport.realPath(work)] + Self.hostileNames)

        let noDirectory = try SessionRun(
            remote: try #require(try Self.streamArguments(directory: root.appendingPathComponent("missing").path, argv: ["git"]).last),
            stubDirectory: stubs, home: root)
        #expect(noDirectory.finish().status == 125)
        let noTool = try SessionRun(
            remote: try #require(try Self.streamArguments(directory: root.path, argv: ["leo-no-such-tool-xyz"]).last),
            stubDirectory: stubs, home: root)
        #expect(noTool.finish().status == 127)
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/perl")))
    func theStreamScriptKillsTheCommandWhenStdinCloses() async throws {
        let root = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let stubs = root.appendingPathComponent("stubs")
        try FileManager.default.createDirectory(at: stubs, withIntermediateDirectories: true)
        let pidFile = root.appendingPathComponent("pid")
        let sleeper = stubs.appendingPathComponent("leo-sleeper")
        try "#!/bin/sh\necho $$ > '\(pidFile.path)'\nexec /bin/sleep \(Int(LeoExecTestSupport.hangGuard * 2))\n"
            .write(to: sleeper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sleeper.path)

        let run = try SessionRun(
            remote: try #require(try Self.streamArguments(directory: root.path, argv: ["leo-sleeper"]).last),
            stubDirectory: stubs, home: root)
        await awaitCondition(timeout: LeoExecTestSupport.hangGuard, message: "the command never started") {
            LeoExecTestSupport.pid(in: pidFile) != nil
        }
        let pid = try #require(LeoExecTestSupport.pid(in: pidFile))
        defer { kill(pid, SIGKILL) }
        #expect(kill(pid, 0) == 0, "the command runs while stdin stays open")

        run.closeStdin()
        await awaitCondition(timeout: LeoExecTestSupport.hangGuard, message: "the command outlived its stdin") { kill(pid, 0) != 0 }
        _ = run.finish()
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
