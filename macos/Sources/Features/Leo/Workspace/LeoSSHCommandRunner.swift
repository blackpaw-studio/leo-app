import Foundation
import LeoKit

/// Runs `LeoCommand`s on a remote machine through its tunnel's ControlMaster, as a mux
/// client. It never opens a connection of its own: with the master gone, a command fails as
/// `.disconnected`, and the socket is checked before ssh is launched so nothing even dials.
struct LeoSSHCommandRunner: LeoStreamingCommandRunner {
    /// ssh's own exit status for a failure of its own.
    static let sshFailureStatus: Int32 = 255
    /// Statuses `LeoSSHCommand.leoExecScript` uses for "folder missing" and "tool missing".
    static let missingFolderStatus: Int32 = 125
    static let missingToolStatus: Int32 = 127

    let sshExecutable: URL
    let command: LeoSSHCommand
    let controlPath: String
    let inspectSocket: @Sendable (String) -> LeoControlSocketState
    let process: LeoExecProcess

    init(
        sshExecutable: URL, command: LeoSSHCommand, controlPath: String,
        inspectSocket: @escaping @Sendable (String) -> LeoControlSocketState = { LeoControlSocket.inspect($0) },
        process: LeoExecProcess = LeoExecProcess()
    ) {
        self.sshExecutable = sshExecutable
        self.command = command
        self.controlPath = controlPath
        self.inspectSocket = inspectSocket
        self.process = process
    }

    func run(_ request: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
        let result = try await process.run(try launch(for: request))
        return try mapped(result, for: request)
    }

    /// The command's stdout as it arrives. The exit status is mapped as `run` maps it, so a
    /// missing tool, a missing folder or a lost connection ends the stream with that error in
    /// place of `.exit`. A command without stdin data runs under `leoStreamExecScript` with ssh's
    /// stdin held open, so ending the stream stops the remote command too, not just local ssh.
    func stream(_ request: LeoCommand) -> LeoCommandStream {
        let launch: LeoExecProcess.Request
        do throws(LeoCommandError) {
            launch = try self.launch(for: request, stopsWhenStdinCloses: request.stdin == nil)
        } catch {
            return .failed(error)
        }
        return .producing { [self] continuation in
            do {
                for try await event in process.stream(launch) {
                    if case .exit(let status, let stderr) = event {
                        _ = try mapped(LeoCommandResult(status: status, stdout: Data(), stderr: stderr), for: request)
                    }
                    continuation.yield(event)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }

    /// The ssh launch for `request`, checked first: refused commands and a missing master never
    /// start ssh.
    private func launch(for request: LeoCommand, stopsWhenStdinCloses: Bool = false) throws(LeoCommandError) -> LeoExecProcess.Request {
        if let reason = request.invalidReason { throw .launchFailed(reason) }
        try requireLiveConnection()
        let arguments: [String]
        do {
            arguments = try command.execArguments(
                controlPath: controlPath, directory: request.directory, argv: request.argv, stopsWhenStdinCloses: stopsWhenStdinCloses)
        } catch {
            throw .launchFailed("cannot build the ssh command")
        }
        return LeoExecProcess.Request(
            executable: sshExecutable, arguments: arguments, directory: nil, environment: nil, stdin: request.stdin,
            timeout: request.timeout, outputLimit: request.outputLimit, keepsStdinOpen: stopsWhenStdinCloses)
    }

    /// No master means no connection: fail now rather than let ssh try to dial.
    private func requireLiveConnection() throws(LeoCommandError) {
        switch inspectSocket(controlPath) {
        case .absent, .stale: throw .disconnected
        case .notASocket, .foreign: throw .launchFailed("the connection's control socket is not usable")
        case .live, .unknown: return
        }
    }

    private func mapped(_ result: LeoCommandResult, for request: LeoCommand) throws(LeoCommandError) -> LeoCommandResult {
        switch result.status {
        case Self.missingToolStatus: throw .toolMissing(request.argv[0])
        case Self.missingFolderStatus: throw .launchFailed("workspace folder is missing")
        case Self.sshFailureStatus:
            // ssh itself failed. With the master gone that is a disconnect; with it live,
            // ssh's own message says why, shown as the server's words, never as ours.
            switch inspectSocket(controlPath) {
            case .absent, .stale: throw .disconnected
            default: throw .launchFailed("ssh: " + LeoSFTPServerText.sanitized(firstLine(of: result.stderr)))
            }
        default: return result
        }
    }

    private func firstLine(of text: String) -> String {
        text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    }
}
