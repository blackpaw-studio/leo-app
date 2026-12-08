import Foundation
import LeoKit

/// Runs `LeoCommand`s on this Mac. The directory becomes the working directory, `PATH` is
/// extended by the Homebrew prefixes, and nothing goes through a shell.
struct LeoLocalCommandRunner: LeoStreamingCommandRunner {
    /// Variables that would redirect git away from the directory it is run in.
    static let repositoryOverrides: Set<String> = [
        "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR", "GIT_PREFIX",
        "GIT_NAMESPACE", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_LITERAL_PATHSPECS", "GIT_OPTIONAL_LOCKS",
    ]

    let lookup: LeoExecutableLookup
    let process: LeoExecProcess
    let baseEnvironment: [String: String]
    let directoryExists: @Sendable (String) -> Bool

    init(
        lookup: LeoExecutableLookup = LeoExecutableLookup(), process: LeoExecProcess = LeoExecProcess(),
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        directoryExists: @escaping @Sendable (String) -> Bool = {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    ) {
        self.lookup = lookup
        self.process = process
        self.baseEnvironment = baseEnvironment
        self.directoryExists = directoryExists
    }

    func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
        try await process.run(try request(for: command))
    }

    /// The command's stdout as it arrives; refused the same way `run` refuses it.
    func stream(_ command: LeoCommand) -> LeoCommandStream {
        do throws(LeoCommandError) {
            return process.stream(try request(for: command))
        } catch {
            return .failed(error)
        }
    }

    /// The launch for `command`, or why it can't start: invalid, tool missing, folder missing.
    private func request(for command: LeoCommand) throws(LeoCommandError) -> LeoExecProcess.Request {
        if let reason = command.invalidReason { throw .launchFailed(reason) }
        let tool = command.argv[0]
        guard let executable = lookup.resolve(tool) else { throw .toolMissing(tool) }
        guard directoryExists(command.directory) else { throw .launchFailed("workspace folder is missing") }
        return LeoExecProcess.Request(
            executable: executable, arguments: Array(command.argv.dropFirst()), directory: command.directory,
            environment: environment(), stdin: command.stdin, timeout: command.timeout, outputLimit: command.outputLimit)
    }

    /// The app's environment minus the repository overrides, with the extended `PATH` and no
    /// credential prompts.
    func environment() -> [String: String] {
        var environment = baseEnvironment.filter { !Self.repositoryOverrides.contains($0.key) }
        environment["PATH"] = lookup.launchPath
        environment["GIT_TERMINAL_PROMPT"] = "0"
        return environment
    }
}
