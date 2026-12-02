import LeoKit

/// A daemon's layout routes as `LeoSectionLayoutWriter` wants them, backed by
/// the injected `DaemonClient` so tests stay off the network.
struct DaemonSectionClient: LeoSectionLayoutClient {
    let connection: DaemonConnection
    let daemonClient: DaemonClient

    func fetchLayout() async throws -> LeoSectionLayout? {
        try await daemonClient.sectionLayout(connection)
    }

    func putLayout(baseRev: Int, sections: [LeoAgentSection]) async throws -> LeoSectionLayout {
        try await daemonClient.putSectionLayout(connection, baseRev, sections)
    }
}
