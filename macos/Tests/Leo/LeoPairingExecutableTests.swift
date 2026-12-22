import Foundation
import LeoKit
import Testing

@testable import Ghostty

/// Which `leo` pairs This Mac.
struct LeoPairingExecutableTests {
    private actor RecordingRunner: LeoProcessRunning {
        private(set) var executables: [String] = []

        func run(executable: String, arguments _: [String], timeout _: TimeInterval) async throws -> LeoProcessResult {
            executables.append(executable)
            return LeoProcessResult(stdout: Data(), stderr: Data(), status: 1)
        }
    }

    private struct NoSecrets: LeoSecretStoring {
        func data(account _: String) throws(LeoKeychainError) -> Data? { nil }
        func set(_: Data, account _: String) throws(LeoKeychainError) {}
        func delete(account _: String) throws(LeoKeychainError) {}
    }

    @Test func theExecutableSettingNamesTheLeoThatPairsThisMac() async {
        let runner = RecordingRunner()
        let defaults = LeoInMemoryDefaults()
        defaults.set("/custom/leo", forKey: "leo.executablePath")
        let cli = LeoCLI(
            runner: runner, candidatePaths: [], path: nil, bundledExecutable: "/bundled/leo",
            markerState: { .absent }, isExecutable: { _ in true }
        )
        let pairing = LeoRuntime.makePairing(
            cli: cli, defaults: defaults, processRunner: runner, sshExecutable: "/usr/bin/ssh",
            localTransport: LeoUnixSocketTransport(), sockets: LeoPairingSocketBook(), secrets: NoSecrets(), computerName: "Test"
        )
        await pairing.bind(.local, to: "local")

        _ = try? await pairing.ensureCredential(for: .local)

        #expect(await runner.executables == ["/custom/leo"])
    }
}
