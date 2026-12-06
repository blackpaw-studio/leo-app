import Foundation
import LeoKit

extension LeoMachineRegistry {
    /// A runner for `git` and `rg` on `host`: a local process for This Mac, a mux client of
    /// that machine's ControlMaster for a remote one. It validates the machine exactly as
    /// `makeFileAccess(for:)` does and throws the same errors (`.disconnected` for a machine
    /// that is gone or disabled, `.unavailable` for a control socket that can't be trusted).
    /// Every runner of a host shares that host's limiter, so at most
    /// `LeoCommandLimiter.defaultPermits` commands run on it at once.
    func makeCommandRunner(for host: LeoHostID) throws -> any LeoCommandRunner {
        let inner: any LeoCommandRunner
        if case .remote = host {
            let remote = try validatedRemoteControlPath(for: host)
            inner = LeoSSHCommandRunner(
                sshExecutable: environment.sshExecutable, command: LeoSSHCommand(configuration: remote.configuration),
                controlPath: remote.controlPath)
        } else {
            inner = LeoLocalCommandRunner()
        }
        return LeoLimitedCommandRunner(wrapping: inner, limiter: commandLimiter(for: host))
    }

    /// The one limiter for `host`, created on first use and dropped when the machine is removed.
    func commandLimiter(for host: LeoHostID) -> LeoCommandLimiter {
        if let existing = commandLimiters[host] { return existing }
        let limiter = LeoCommandLimiter()
        commandLimiters[host] = limiter
        return limiter
    }

    /// The one `git version` cache for `host`, shared by every workspace on it.
    func gitVersionCache(for host: LeoHostID) -> LeoGitVersionCache {
        if let existing = gitVersionCaches[host] { return existing }
        let cache = LeoGitVersionCache()
        gitVersionCaches[host] = cache
        return cache
    }
}
