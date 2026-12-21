import Foundation
import LeoKit
import Testing

@testable import Ghostty

private let leoPath = "/usr/local/bin/leo"

private actor ScriptedProcessRunner: LeoProcessRunning {
    private(set) var calls: [(executable: String, arguments: [String])] = []
    private var script: [LeoProcessResult]
    init(_ script: [LeoProcessResult]) { self.script = script }

    func run(executable: String, arguments: [String], timeout _: TimeInterval) async throws -> LeoProcessResult {
        calls.append((executable, arguments))
        return script.isEmpty ? LeoProcessResult(stdout: Data(), stderr: Data(), status: 99) : script.removeFirst()
    }
}

private func output(_ json: String, status: Int32 = 0) -> LeoProcessResult {
    LeoProcessResult(stdout: Data(json.utf8), stderr: Data(), status: status)
}

private func payloadOutput(expiresAt: String = "2999-01-01T00:00:00Z") -> LeoProcessResult {
    output("""
    {"daemon_id":"d-remote","name":"studio","urls":["http://10.0.0.2:8123"],"pairing_code":"WXYZ-9999",
     "warnings":[],"expires_at":"\(expiresAt)","qr_payload":"leo://pair?c=WXYZ-9999"}
    """)
}

private let studio = LeoHostConfiguration(name: "studio", sshTarget: "evan@studio", remoteLeoPath: "~/.local/bin/leo")

private func source(_ runner: ScriptedProcessRunner, localRunner: ScriptedProcessRunner? = nil) -> LeoMachinePairCodeSource {
    LeoMachinePairCodeSource(
        local: LeoPairingService(cli: LeoCLI(
            runner: localRunner ?? runner, candidatePaths: [leoPath], path: nil, bundledExecutable: nil,
            markerState: { .absent }, expandTilde: { $0 }, isExecutable: { $0 == leoPath }
        )),
        processRunner: runner, sshExecutable: "/usr/bin/ssh", configuration: { $0 == .remote("studio") ? studio : nil }
    )
}

struct LeoMachinePairCodeSourceTests {
    @Test func aRemoteHostRunsLeoPairJSONOverSSHAtItsRemoteLeoPath() async throws {
        let runner = ScriptedProcessRunner([payloadOutput()])

        let ticket = try await source(runner).ticket(for: .remote("studio"))

        #expect(ticket == LeoPairingTicket(daemonID: "d-remote", pairingCode: "WXYZ-9999"))
        let call = try #require(await runner.calls.first)
        #expect(call.executable == "/usr/bin/ssh")
        #expect(call.arguments.contains("evan@studio"))
        #expect(call.arguments.last?.contains("pair") == true)
        #expect(call.arguments.last?.contains("--json") == true)
        #expect(call.arguments.last?.contains("bin/leo") == true)
    }

    @Test func aDisconnectMapsToUnreachable() async {
        let runner = ScriptedProcessRunner([LeoProcessResult(stdout: Data(), stderr: Data("ssh: connect failed".utf8), status: 255)])
        await #expect(throws: LeoDevicePairingError.unreachable("studio is unreachable")) {
            try await source(runner).ticket(for: .remote("studio"))
        }
    }

    @Test func webDisabledMapsToDevicesUnavailable() async {
        let runner = ScriptedProcessRunner([output(#"{"error":"web_disabled","message":"off"}"#, status: 1)])
        await #expect(throws: LeoDevicePairingError.devicesUnavailable) { try await source(runner).ticket(for: .remote("studio")) }
    }

    @Test func anExpiredPayloadIsAFailure() async {
        let runner = ScriptedProcessRunner([payloadOutput(expiresAt: "2001-01-01T00:00:00Z")])
        await #expect(throws: LeoDevicePairingError.self) { try await source(runner).ticket(for: .remote("studio")) }
    }

    @Test func anUnknownRemoteIsUnreachable() async {
        await #expect(throws: LeoDevicePairingError.unreachable("ghost is not configured")) {
            try await source(ScriptedProcessRunner([])).ticket(for: .remote("ghost"))
        }
    }

    @Test func thisMacGoesThroughLeoCLINotSSH() async throws {
        let sshRunner = ScriptedProcessRunner([])
        let cliRunner = ScriptedProcessRunner([payloadOutput()])

        let ticket = try await source(sshRunner, localRunner: cliRunner).ticket(for: .local)

        #expect(ticket.daemonID == "d-remote")
        #expect(await cliRunner.calls.map(\.arguments) == [["pair", "--json"]])
        #expect(await sshRunner.calls.isEmpty)
    }

    @Test func aMissingLocalLeoIsUnreachable() async {
        let runner = ScriptedProcessRunner([])
        let missing = LeoMachinePairCodeSource(
            local: LeoPairingService(cli: LeoCLI(
                runner: runner, candidatePaths: [], path: nil, bundledExecutable: nil,
                markerState: { .absent }, expandTilde: { $0 }, isExecutable: { _ in false }
            )),
            processRunner: runner, sshExecutable: "/usr/bin/ssh", configuration: { _ in nil }
        )
        await #expect(throws: LeoDevicePairingError.unreachable("localhost is unreachable")) { try await missing.ticket(for: .local) }
    }
}
