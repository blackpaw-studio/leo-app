import Foundation

/// Remembers `git version` for one host, so every workspace on it asks once. A missing or
/// unreadable git isn't remembered: installing git later should be noticed.
public actor LeoGitVersionCache {
    private var known: LeoGitVersion?
    private var inFlight: Task<Result<LeoGitVersion?, LeoCommandError>, Never>?

    public init() {}

    /// The host's git version, or nil when git isn't installed or its output isn't understood.
    public func version(
        runner: any LeoCommandRunner, directory: String
    ) async throws(LeoCommandError) -> LeoGitVersion? {
        if let known { return known }
        let task: Task<Result<LeoGitVersion?, LeoCommandError>, Never>
        if let inFlight {
            task = inFlight
        } else {
            task = Task { await Self.fetch(runner: runner, directory: directory) }
            inFlight = task
        }
        let outcome = await task.value
        inFlight = nil
        switch outcome {
        case .success(let version):
            if let version { known = version }
            return version
        case .failure(let error):
            throw error
        }
    }

    private static func fetch(
        runner: any LeoCommandRunner, directory: String
    ) async -> Result<LeoGitVersion?, LeoCommandError> {
        do throws(LeoCommandError) {
            let result = try await runner.run(LeoGitCommand(directory: directory).version())
            guard result.status == 0 else { return .success(nil) }
            return .success(LeoGitVersion.parse(String(decoding: result.stdout, as: UTF8.self)))
        } catch {
            if case .toolMissing = error { return .success(nil) }
            return .failure(error)
        }
    }
}
