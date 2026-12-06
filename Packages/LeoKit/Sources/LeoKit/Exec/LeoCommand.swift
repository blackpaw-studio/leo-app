import Foundation

/// One process invocation on a target host. Builders produce these values and never
/// shell text; runners are the only place a command becomes a process.
public struct LeoCommand: Sendable, Equatable {
    /// `argv[0]` is a bare tool name: `git` or `rg`.
    public let argv: [String]
    /// Absolute path of the working directory on the target host.
    public let directory: String
    public let stdin: Data?
    public let timeout: Duration
    /// Bytes of stdout kept before the run fails as `.outputTooLarge`.
    public let outputLimit: Int

    public init(argv: [String], directory: String, stdin: Data? = nil, timeout: Duration, outputLimit: Int) {
        self.argv = argv
        self.directory = directory
        self.stdin = stdin
        self.timeout = timeout
        self.outputLimit = outputLimit
    }

    /// Tools a runner will launch. Anything else is refused before a process exists.
    public static let allowedTools: Set<String> = ["git", "rg"]

    /// Why a runner must refuse this command, or nil when it is launchable. A real
    /// filename cannot contain NUL, so builders never throw: runners enforce this.
    public var invalidReason: String? {
        guard let tool = argv.first else { return "empty argv" }
        guard Self.allowedTools.contains(tool) else { return "unsupported tool \(tool)" }
        if argv.contains(where: { $0.contains("\u{0}") }) { return "argument contains NUL" }
        if directory.contains("\u{0}") { return "directory contains NUL" }
        guard directory.hasPrefix("/") else { return "directory is not absolute" }
        return nil
    }
}

public struct LeoCommandResult: Sendable, Equatable {
    public let status: Int32
    public let stdout: Data
    public let stderr: String

    public init(status: Int32, stdout: Data, stderr: String) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum LeoCommandError: Error, Equatable, Sendable {
    case disconnected
    case toolMissing(String)
    case timedOut
    case outputTooLarge
    case cancelled
    case launchFailed(String)
}

public protocol LeoCommandRunner: Sendable {
    func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult
}
