import Foundation
import LeoKit

enum LeoSSHCommandError: Error, Equatable, Sendable {
    case invalidConfiguration([LeoHostValidationError])
    case invalidSocketPath
    case invalidControlPath
    case invalidPort
}

/// A loopback address a forward listens on. Both are bound so `localhost`
/// reaches the forward whichever family the web view resolves it to; nothing
/// but loopback is ever bound.
enum LeoLoopbackAddress: String, Sendable, CaseIterable {
    case ipv4 = "127.0.0.1"
    case ipv6 = "[::1]"
}

/// What a mux client asks the ControlMaster to do with a port forward.
enum LeoForwardOperation: String, Sendable {
    case forward
    case cancel
}

struct LeoSSHCommand: Sendable {
    let configuration: LeoHostConfiguration

    /// The tunnel process is also the host's ControlMaster, listening on
    /// `controlPath` (an app-owned path, never the user's own master), so
    /// SFTP sessions multiplex over this one connection and die with it.
    /// `ControlPersist=no` keeps the master in this process instead of
    /// letting a user config fork it into the background. A nil
    /// `controlPath` (one ssh can't use, or one occupied by something that
    /// isn't a socket) runs the tunnel without multiplexing at all --
    /// `ControlPath=none` also overrides a user config's own -- so the
    /// tunnel still works and only file access is lost.
    func tunnelArguments(localSocketPath: String, remoteSocketPath: String, controlPath: String?) throws -> [String] {
        try validateConfiguration()
        try validateLocalSocketPath(localSocketPath)
        try validateSocketPath(remoteSocketPath)
        var arguments = [
            "-n", "-N",
            "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=yes",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ConnectTimeout=10",
            "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=3"
        ]
        if let controlPath {
            try validateControlPath(controlPath)
            arguments += ["-o", "ControlMaster=yes", "-o", "ControlPath=\(controlPath)", "-o", "ControlPersist=no"]
        } else {
            arguments += ["-o", "ControlMaster=no", "-o", "ControlPath=none"]
        }
        arguments += ["-o", "StreamLocalBindUnlink=yes"]
        appendIdentityAndPort(to: &arguments)
        arguments += ["-L", "\(localSocketPath):\(remoteSocketPath)", target]
        return arguments
    }

    /// `ssh -s <target> sftp` as a mux client of the tunnel's master at
    /// `controlPath`. ssh tries the ControlPath before dialling; with the
    /// master gone it would open a fresh connection, which
    /// `ProxyCommand=/usr/bin/false` turns into an immediate failure
    /// instead. `-T`: a pty would corrupt the binary protocol.
    /// The rest are the overrides OpenSSH's own `sftp(1)` passes, so a user
    /// config can't break or widen the session: `ClearAllForwardings` (its
    /// forwards -- including the tunnel's -- are not re-requested per
    /// session), `RemoteCommand=none` (it would replace the subsystem),
    /// no agent or X11 forwarding, and no `LocalCommand`.
    func sftpArguments(controlPath: String) throws -> [String] {
        var arguments = try sftpClientArguments(controlPath: controlPath)
        arguments += ["-s", target, "sftp"]
        return arguments
    }

    /// Fallback when sshd explicitly rejects its SFTP subsystem: starts a
    /// fixed server command through the same ControlMaster. The command
    /// checks standard macOS, BSD, and Linux paths without interpolating
    /// configuration or other user-controlled shell text.
    func sftpBootstrapArguments(controlPath: String) throws -> [String] {
        var arguments = try sftpClientArguments(controlPath: controlPath)
        arguments += [target, Self.sftpServerBootstrapCommand]
        return arguments
    }

    /// `ssh -O forward|cancel -L <address>:<local>:localhost:<remotePort>` as
    /// a mux client of the tunnel's master at `controlPath`: the forward
    /// lives and dies with that one connection. One call per loopback
    /// `address`. The SFTP client's overrides minus
    /// `ClearAllForwardings=yes`, which would clear the very `-L` being
    /// requested.
    func forwardArguments(controlPath: String, local: Int, remotePort: Int, op: LeoForwardOperation, address: LeoLoopbackAddress) throws -> [String] {
        let spec = try forwardSpec(local: local, remotePort: remotePort, address: address)
        var arguments = try muxClientArguments(controlPath: controlPath, clearsForwardings: false, isSession: false)
        arguments += ["-O", op.rawValue, "-L", spec, target]
        return arguments
    }

    /// Fallback when there is no ControlMaster to multiplex over (a nil
    /// `multiplexingControlPath`): one `ssh -N -L` process per forward,
    /// carrying the tunnel's flags without a master of its own, listening on
    /// each of `addresses`.
    func forwardProcessArguments(local: Int, remotePort: Int, addresses: [LeoLoopbackAddress]) throws -> [String] {
        try validateConfiguration()
        let specs = try addresses.map { try forwardSpec(local: local, remotePort: remotePort, address: $0) }
        var arguments = [
            "-n", "-N",
            "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=yes",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=3",
            "-o", "ControlMaster=no", "-o", "ControlPath=none"
        ]
        appendIdentityAndPort(to: &arguments)
        arguments += specs.flatMap { ["-L", $0] }
        arguments.append(target)
        return arguments
    }

    private func forwardSpec(local: Int, remotePort: Int, address: LeoLoopbackAddress) throws -> String {
        guard Self.validForwardPorts.contains(local), Self.validForwardPorts.contains(remotePort) else {
            throw LeoSSHCommandError.invalidPort
        }
        return "\(address.rawValue):\(local):localhost:\(remotePort)"
    }

    private static let validForwardPorts = 1...65_535

    private func sftpClientArguments(controlPath: String) throws -> [String] {
        try muxClientArguments(controlPath: controlPath, clearsForwardings: true, isSession: true)
    }

    /// `isSession`: an SFTP session needs `-T` (a pty would corrupt the binary
    /// protocol); a control request has no session to configure.
    private func muxClientArguments(controlPath: String, clearsForwardings: Bool, isSession: Bool) throws -> [String] {
        try validateConfiguration()
        try validateControlPath(controlPath)
        var arguments = isSession ? ["-T"] : []
        arguments += [
            "-o", "BatchMode=yes",
            "-o", "ControlMaster=no",
            "-o", "ControlPath=\(controlPath)",
            "-o", "ProxyCommand=/usr/bin/false"
        ]
        if clearsForwardings { arguments += ["-o", "ClearAllForwardings=yes"] }
        arguments += [
            "-o", "RemoteCommand=none",
            "-o", "ForwardAgent=no",
            "-o", "ForwardX11=no",
            "-o", "PermitLocalCommand=no"
        ]
        appendIdentityAndPort(to: &arguments)
        return arguments
    }

    /// The marker lets the local process boundary distinguish a missing
    /// server from an ssh failure (which exits 255). Keep both strings
    /// fixed: remote shell input must never contain host configuration,
    /// paths supplied by the user, or file names.
    static let missingSFTPServerMarker = "leo: no supported sftp-server found"
    static let sftpServerBootstrapCommand = "exec /bin/sh -c 'if [ -x /usr/libexec/sftp-server ]; then exec /usr/libexec/sftp-server; elif [ -x /usr/lib/openssh/sftp-server ]; then exec /usr/lib/openssh/sftp-server; elif [ -x /usr/libexec/openssh/sftp-server ]; then exec /usr/libexec/openssh/sftp-server; elif [ -x /usr/lib/ssh/sftp-server ]; then exec /usr/lib/ssh/sftp-server; elif [ -x /usr/local/libexec/sftp-server ]; then exec /usr/local/libexec/sftp-server; else printf \"%s\\n\" \"leo: no supported sftp-server found\" >&2; exit 127; fi'"

    /// The fixed script every `LeoSSHCommandRunner` command runs on the remote host. It holds no
    /// host configuration, path, pattern or file name: those travel only as quoted positional
    /// arguments (`$1` is the directory, the rest is the command). `PATH` is extended because
    /// a non-interactive ssh session often lacks Homebrew and cargo. Exit 125 means the
    /// directory is missing and 127 that the tool is.
    static let leoExecScript =
        #"PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.cargo/bin:$HOME/.local/bin"; export PATH; "#
        + #"cd -- "$1" || exit 125; shift; command -v -- "$1" >/dev/null || exit 127; exec "$@""#

    /// The script for a streamed command (no stdin data). A cancelled stream only kills the
    /// local ssh, and without a pty the remote command gets no SIGHUP, so it would run on to the
    /// end of its scan. Here the command runs in the background while a watcher reads the
    /// session's stdin, which the local side holds open; when ssh goes away that stdin hits EOF
    /// and the watcher signals the whole process group, which sshd made for this session alone
    /// (it calls setsid for a session without a pty). Otherwise the command's exit status is
    /// passed through and the watcher is stopped. The checks and their 125/127 are as above.
    static let leoStreamExecScript =
        #"PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.cargo/bin:$HOME/.local/bin"; export PATH; "#
        + #"cd -- "$1" || exit 125; shift; command -v -- "$1" >/dev/null || exit 127; "#
        + #"exec 3<&0 </dev/null; "$@" 3<&- & leo_pid=$!; "#
        + #"(cat <&3 >/dev/null 2>&1; kill -TERM 0) >/dev/null 2>&1 & leo_watch=$!; exec 3<&-; "#
        + #"wait "$leo_pid"; leo_status=$?; kill "$leo_watch" 2>/dev/null; exit "$leo_status""#

    /// `ssh <target> /bin/sh -c '<leoExecScript>' leo-exec '<directory>' '<argv>'…` as a mux
    /// client of the tunnel's master at `controlPath`, with the same overrides as the SFTP
    /// client (no pty, no forwarding, never a connection of its own). No caller passes shell
    /// text: each of `directory` and `argv` is quoted as one word, and a NUL in any of them is
    /// refused. `execArguments(remoteCommand:)` below opens a fresh connection and stays for
    /// its existing callers.
    /// `stopsWhenStdinCloses` runs `leoStreamExecScript` instead, for a streamed command whose
    /// runner holds ssh's stdin open.
    func execArguments(controlPath: String, directory: String, argv: [String], stopsWhenStdinCloses: Bool = false) throws -> [String] {
        var arguments = try muxClientArguments(controlPath: controlPath, clearsForwardings: true, isSession: true)
        let script = stopsWhenStdinCloses ? Self.leoStreamExecScript : Self.leoExecScript
        let words = ["/bin/sh", "-c", try leoShellQuote(script), "leo-exec", try leoShellQuote(directory)]
            + (try argv.map(leoShellQuote))
        arguments += [target, words.joined(separator: " ")]
        return arguments
    }

    func execArguments(remoteCommand: [String]) throws -> [String] {
        try validateConfiguration()
        var arguments = ["-o", "BatchMode=yes"]
        appendIdentityAndPort(to: &arguments)
        arguments += [target, try remoteCommand.map(remoteArgument).joined(separator: " ")]
        return arguments
    }

    /// `env -u TMUX -u TMUX_PANE` prefix matches the local attach command
    /// (`LeoAttachCommand.build`): the new tab must not inherit the
    /// surrounding tmux session's `TMUX`/`TMUX_PANE`.
    func attachShellCommand(agent: String, features: LeoDaemonFeatures = .none) throws -> String {
        try validateConfiguration()
        var parts = ["env", "-u", "TMUX", "-u", "TMUX_PANE", "ssh", "-t"]
        if let identityFile = configuration.identityFile {
            parts += ["-i", try leoShellQuote(identityFile)]
        }
        if let port = configuration.port {
            parts += ["-p", try leoShellQuote(String(port))]
        }
        parts += [try leoShellQuote(target), try leoShellQuote(remoteAttachCommand(agent: agent, features: features))]
        return parts.joined(separator: " ")
    }

    /// The drawer Terminal's remote shell: the same transport and `env -u TMUX`
    /// prefix as `attachShellCommand`, running the remote leo's
    /// `agent shell -- <name>` (a login shell in the agent's workspace on
    /// that machine). Refuses a name with a control newline or NUL.
    func shellCommand(agent: String) throws -> String {
        try validateConfiguration()
        var parts = ["env", "-u", "TMUX", "-u", "TMUX_PANE", "ssh", "-t"]
        if let identityFile = configuration.identityFile {
            parts += ["-i", try leoShellQuote(identityFile)]
        }
        if let port = configuration.port {
            parts += ["-p", try leoShellQuote(String(port))]
        }
        parts += [try leoShellQuote(target), try leoShellQuote(remoteShellCommand(agent: agent))]
        return parts.joined(separator: " ")
    }

    func remoteShellCommand(agent: String) throws -> String {
        try validateConfiguration()
        guard !agent.isEmpty, !agent.contains(where: { $0 == "\0" || $0 == "\n" || $0 == "\r" }) else {
            throw LeoAttachCommandError.invalidAgentName
        }
        return "\(try remoteLeoCommand()) agent shell -- \(try leoShellQuote(agent))"
    }

    /// `attachShellCommand` for a dispatch subagent (B-266). The remote leo
    /// is local to that host, so no `--host`. `--rw` (B-288) only when the
    /// remote leo has it.
    func attachShellCommand(dispatchID: String, access: LeoDispatchAccess = .readOnly) throws -> String {
        try validateConfiguration()
        guard !dispatchID.isEmpty, !dispatchID.hasPrefix("-"),
              !dispatchID.contains(where: { $0 == "\0" || $0 == "\n" || $0 == "\r" }) else {
            throw LeoAttachCommandError.invalidDispatchID
        }
        var parts = ["env", "-u", "TMUX", "-u", "TMUX_PANE", "ssh", "-t"]
        if let identityFile = configuration.identityFile {
            parts += ["-i", try leoShellQuote(identityFile)]
        }
        if let port = configuration.port {
            parts += ["-p", try leoShellQuote(String(port))]
        }
        parts += [try leoShellQuote(target), try leoShellQuote(remoteDispatchAttachCommand(dispatchID: dispatchID, access: access))]
        return parts.joined(separator: " ")
    }

    private func remoteDispatchAttachCommand(dispatchID: String, access: LeoDispatchAccess) throws -> String {
        let arguments = ["dispatch", "attach"] + access.attachArguments + [try leoShellQuote(dispatchID)]
        return "\(try remoteLeoCommand()) \(arguments.joined(separator: " "))"
    }

    func remoteAttachCommand(agent: String, features: LeoDaemonFeatures = .none) throws -> String {
        try validateConfiguration()
        let arguments = ["agent", "attach"] + features.attachPlacementArguments + ["--", try leoShellQuote(agent)]
        return "\(try remoteLeoCommand()) \(arguments.joined(separator: " "))"
    }

    /// No `env -u TMUX ...` prefix, matching the local logs command
    /// (`LeoLogsCommand.build`) -- logs is a one-shot stream, not a tmux
    /// attach, so there's nothing to unset.
    func logsShellCommand(agent: String) throws -> String {
        try validateConfiguration()
        var parts = ["ssh", "-t"]
        if let identityFile = configuration.identityFile {
            parts += ["-i", try leoShellQuote(identityFile)]
        }
        if let port = configuration.port {
            parts += ["-p", try leoShellQuote(String(port))]
        }
        parts += [try leoShellQuote(target), try leoShellQuote(remoteLogsCommand(agent: agent))]
        return parts.joined(separator: " ")
    }

    func remoteLogsCommand(agent: String) throws -> String {
        try validateConfiguration()
        return "\(try remoteLeoCommand()) agent logs -f -- \(try leoShellQuote(agent))"
    }

    func remoteHomeCommand() throws -> [String] {
        try validateConfiguration()
        var arguments = ["-o", "BatchMode=yes"]
        appendIdentityAndPort(to: &arguments)
        arguments += [target, "printf %s \"$HOME\""]
        return arguments
    }

    func resolvedRemoteSocketPath(home: String) throws -> String {
        try validateConfiguration()
        let path: String
        if configuration.remoteSocketPath.hasPrefix("~/") {
            path = home + configuration.remoteSocketPath.dropFirst()
        } else {
            path = configuration.remoteSocketPath
        }
        try validateSocketPath(path)
        guard path.hasPrefix("/") else { throw LeoSSHCommandError.invalidSocketPath }
        return path
    }

    private var target: String {
        if let user = configuration.user { return "\(user)@\(configuration.host)" }
        return configuration.host
    }

    private func appendIdentityAndPort(to arguments: inout [String]) {
        if let identityFile = configuration.identityFile {
            arguments += ["-i", identityFile]
        }
        if let port = configuration.port {
            arguments += ["-p", String(port)]
        }
    }

    private func remoteArgument(_ argument: String) throws -> String {
        if argument == configuration.remoteLeoPath {
            return try remoteLeoCommand()
        }
        return try leoShellQuote(argument)
    }

    private func remoteLeoCommand() throws -> String {
        guard configuration.remoteLeoPath.hasPrefix("~/") else {
            return try leoShellQuote(configuration.remoteLeoPath)
        }
        return "~/" + (try leoShellQuote(String(configuration.remoteLeoPath.dropFirst(2))))
    }

    private func validateSocketPath(_ path: String) throws {
        guard !path.isEmpty, !path.contains(":"), !path.contains("\0") else {
            throw LeoSSHCommandError.invalidSocketPath
        }
    }

    private func validateLocalSocketPath(_ path: String) throws {
        try validateSocketPath(path)
        guard path.utf8.count <= 100 else { throw LeoSSHCommandError.invalidSocketPath }
    }

    /// ssh binds `<ControlPath>.<16 random chars>` before renaming it into
    /// place, so the path gets 104 - 1 (NUL) - 17 = 86 bytes. Only
    /// characters ssh's `-o` parser and `%`-token expansion pass through
    /// untouched are allowed.
    static func isValidControlPath(_ path: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._+-")
        return path.hasPrefix("/") && path.utf8.count <= 86 && path.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private func validateControlPath(_ path: String) throws {
        guard Self.isValidControlPath(path) else { throw LeoSSHCommandError.invalidControlPath }
    }

    private func validateConfiguration() throws {
        let errors = configuration.validate()
        guard errors.isEmpty else { throw LeoSSHCommandError.invalidConfiguration(errors) }
    }
}
