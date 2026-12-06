import Darwin
import Foundation

/// Why a child could not be started.
struct LeoSpawnError: Error {
    let message: String
}

/// A started child and the parent's ends of its pipes, all non-blocking.
struct LeoSpawnedProcess {
    /// The child's pid, which is also its process group id.
    let pid: pid_t
    let stdout: Int32
    let stderr: Int32
    /// The write end of the child's stdin; nil when it reads `/dev/null`.
    let stdin: Int32?
}

/// `posix_spawn` with what `Foundation.Process` can't do: the child leads its own process
/// group, so a timeout or cancel can signal the whole group (a git hook or filter and
/// whatever it started) with `killpg`, not just the immediate child.
enum LeoPosixSpawn {
    static func launch(
        executable: URL, arguments: [String], directory: String?, environment: [String: String]?, hasStdin: Bool
    ) throws(LeoSpawnError) -> LeoSpawnedProcess {
        var fds: [Int32] = []
        func fail(_ message: String) -> LeoSpawnError {
            fds.forEach { _ = close($0) }
            return LeoSpawnError(message: message)
        }
        let name = executable.lastPathComponent
        guard let out = pipePair(), let err = pipePair() else { throw fail("cannot run \(name): out of file descriptors") }
        fds += [out.read, out.write, err.read, err.write]
        var inPair: (read: Int32, write: Int32)?
        if hasStdin {
            guard let made = pipePair() else { throw fail("cannot run \(name): out of file descriptors") }
            inPair = made
            fds += [made.read, made.write]
        }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, out.write, 1)
        posix_spawn_file_actions_adddup2(&actions, err.write, 2)
        if let inPair {
            posix_spawn_file_actions_adddup2(&actions, inPair.read, 0)
        } else {
            posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        }
        if let directory { posix_spawn_file_actions_addchdir_np(&actions, directory) }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var defaultSignals = sigset_t()
        sigfillset(&defaultSignals)
        var emptyMask = sigset_t()
        sigemptyset(&emptyMask)
        posix_spawnattr_setsigdefault(&attributes, &defaultSignals)
        posix_spawnattr_setsigmask(&attributes, &emptyMask)
        posix_spawnattr_setpgroup(&attributes, 0)  // a new group led by the child
        // CLOEXEC_DEFAULT: only the descriptors set up above reach the child.
        posix_spawnattr_setflags(
            &attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))

        var argv = cStrings([executable.path] + arguments)
        var envp = cStrings((environment ?? ProcessInfo.processInfo.environment).map { "\($0.key)=\($0.value)" })
        defer { (argv + envp).forEach { free($0) } }

        var pid: pid_t = 0
        let status = posix_spawn(&pid, executable.path, &actions, &attributes, &argv, &envp)
        guard status == 0 else { throw fail("cannot run \(name): \(String(cString: strerror(status)))") }

        // The child owns its copies now; the parent keeps only the ends it reads or writes.
        _ = close(out.write)
        _ = close(err.write)
        if let inPair { _ = close(inPair.read) }
        for descriptor in [out.read, err.read] + (inPair.map { [$0.write] } ?? []) {
            _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        }
        // A tool that exits before reading all of stdin must not kill the app with SIGPIPE.
        if let inPair { _ = fcntl(inPair.write, F_SETNOSIGPIPE, 1) }
        return LeoSpawnedProcess(pid: pid, stdout: out.read, stderr: err.read, stdin: inPair?.write)
    }

    /// A pipe whose two ends close on exec, so a later spawn never inherits them.
    private static func pipePair() -> (read: Int32, write: Int32)? {
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { return nil }
        for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }
        return (ends[0], ends[1])
    }

    /// A nil-terminated array of `strdup`ed strings, freed by the caller.
    private static func cStrings(_ strings: [String]) -> [UnsafeMutablePointer<CChar>?] {
        strings.map { strdup($0) } + [nil]
    }
}
