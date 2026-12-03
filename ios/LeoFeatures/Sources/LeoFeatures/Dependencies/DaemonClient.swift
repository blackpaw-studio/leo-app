import ComposableArchitecture
import Foundation
import LeoKit

/// A control operation on one agent.
public enum AgentCommand: Equatable, Sendable {
    /// Compacts the conversation (`agent_control`).
    case compact
    /// Drops the conversation and starts a fresh one (`agent_control`).
    case clear
    case interrupt
    case restart
    case setEnvironments([String])
    case start
    case stop
}

/// Talks to paired daemons' web listeners.
@DependencyClient
public struct DaemonClient: Sendable {
    /// Redeems a `leo pair` code at one origin.
    public var pair: @Sendable (_ baseURL: URL, _ code: String, _ deviceName: String, _ cfAccess: LeoCFAccessCredentials?) async throws -> LeoPairingGrant
    public var fetchState: @Sendable (_ connection: DaemonConnection) async throws -> LeoObservedState
    /// One event-stream connection; it ends when the daemon closes it.
    public var events: @Sendable (_ connection: DaemonConnection) -> AsyncThrowingStream<LeoObserveEvent, any Error> = { _ in .finished() }
    public var perform: @Sendable (_ connection: DaemonConnection, _ agent: String, _ command: AgentCommand) async throws -> Void
    /// `POST /api/v1/agents/{name}/message` (`agent_control`): hands the text to
    /// the agent now, or queues it for when it can.
    public var sendMessage: @Sendable (_ connection: DaemonConnection, _ agent: String, _ text: String) async throws -> LeoMessageDelivery
    public var environmentNames: @Sendable (_ connection: DaemonConnection) async throws -> [String]
    /// `GET /api/v1/appearance/rules` (`agent_appearance`): the rules, to
    /// name one in a source line.
    public var appearanceRules: @Sendable (_ connection: DaemonConnection) async throws -> [LeoAppearanceRule]
    /// `PUT /api/v1/agents/{name}/appearance`: the agent's resolved
    /// appearance after the write, nil when nothing is set.
    public var setAppearance: @Sendable (
        _ connection: DaemonConnection, _ agent: String, _ emoji: LeoAppearanceChange<String>, _ color: LeoAppearanceChange<LeoAppearanceColor>
    ) async throws -> LeoAgentAppearance?
    /// `DELETE /api/v1/agents/{name}/tasks/{id}` (`agent_progress`): dismisses a failed task.
    public var dismissTask: @Sendable (_ connection: DaemonConnection, _ agent: String, _ id: String) async throws -> Void
    /// `GET /api/v1/machine`: one load sample (leo >= 0.57, `machine_stats`).
    public var machineStats: @Sendable (_ connection: DaemonConnection) async throws -> LeoMachineStats
    /// `PUT /api/v1/devices/{id}/push`: how the daemon pushes to this device.
    public var setPush: @Sendable (_ connection: DaemonConnection, _ deviceID: String, _ registration: LeoPushRegistration) async throws -> Void
    /// `DELETE /api/v1/devices/{id}/push`.
    public var deletePush: @Sendable (_ connection: DaemonConnection, _ deviceID: String) async throws -> Void
    /// B-324 (`agent_move`): the hosts the daemon can move an agent to, from its
    /// config; `.unavailable` when they can't be read.
    public var moveHosts: @Sendable (_ connection: DaemonConnection) async -> LeoMoveDestinations = { _ in .unavailable }
    /// B-324 (`agent_move`): starts a move or copy and follows its job (`POST
    /// /api/agent/{name}/move`, then `GET /api/agent/moves/{id}`) to its
    /// outcome. A refusal at start throws.
    public var move: @Sendable (_ connection: DaemonConnection, _ agent: String, _ request: LeoMoveRequest) async throws -> LeoAgentMoveOutcome
    /// `GET /api/v1/sidebar/layout` (`sidebar_layout`): the daemon's sections;
    /// nil when it has none to give (an old daemon, or a store that failed at boot).
    public var sectionLayout: @Sendable (_ connection: DaemonConnection) async throws -> LeoSectionLayout?
    /// `PUT /api/v1/sidebar/layout`: stores `sections` if `baseRev` is still
    /// current; a stale one throws `LeoSectionLayoutError.conflict`.
    public var putSectionLayout: @Sendable (
        _ connection: DaemonConnection, _ baseRev: Int, _ sections: [LeoAgentSection]
    ) async throws -> LeoSectionLayout
}

/// A stats sample is polled every few seconds, so a slow daemon is skipped
/// quickly rather than held for the default request timeout.
private let machineStatsTimeout: TimeInterval = 3

extension DaemonClient: DependencyKey {
    public static let testValue = DaemonClient()

    public static var liveValue: DaemonClient {
        let session = URLSession(configuration: .default)
        @Sendable func client(_ connection: DaemonConnection, timeout: TimeInterval? = nil) -> LeoWebDaemonClient {
            let transport = LeoHTTPSTransport(endpoint: connection.endpoint, session: session)
            return timeout.map { LeoWebDaemonClient(transport: transport, defaultTimeout: $0) } ?? LeoWebDaemonClient(transport: transport)
        }
        @Sendable func appearance(_ connection: DaemonConnection) -> any LeoAppearanceAPI {
            LeoConfigHTTPClient(prefix: LeoConfigHTTPClient.webPrefix, transport: LeoHTTPSTransport(endpoint: connection.endpoint, session: session))
        }
        @Sendable func taskAPI(_ connection: DaemonConnection) -> any LeoAgentTaskAPI {
            LeoConfigHTTPClient(prefix: LeoConfigHTTPClient.webPrefix, transport: LeoHTTPSTransport(endpoint: connection.endpoint, session: session))
        }
        @Sendable func hosts(_ connection: DaemonConnection) -> any LeoConfigClient {
            LeoConfigHTTPClient(prefix: LeoConfigHTTPClient.webPrefix, transport: LeoHTTPSTransport(endpoint: connection.endpoint, session: session))
        }
        return DaemonClient(
            pair: { baseURL, code, deviceName, cfAccess in
                let transport = LeoHTTPSTransport(endpoint: LeoRemoteEndpoint(baseURL: baseURL, token: nil, cfAccess: cfAccess), session: session)
                return try await LeoWebDaemonClient.pair(code: code, deviceName: deviceName, transport: transport)
            },
            fetchState: { try await client($0).fetchState() },
            events: { client($0).events() },
            perform: { connection, agent, command in
                let client = client(connection)
                switch command {
                case .compact: try await client.compact(agent, instructions: nil)
                case .clear: try await client.clear(agent)
                case .interrupt: try await client.interrupt(agent)
                case .restart: try await client.restart(agent)
                case .setEnvironments(let names): try await client.setEnvironments(agent, names: names)
                case .start: try await client.start(agent)
                case .stop: try await client.stop(agent)
                }
            },
            sendMessage: { connection, agent, text in try await client(connection).message(agent, text: text) },
            environmentNames: { try await client($0).environmentNames() },
            appearanceRules: { try await appearance($0).appearanceRules().rules },
            setAppearance: { connection, agent, emoji, color in
                try await appearance(connection).setAgentAppearance(name: agent, emoji: emoji, color: color).appearance
            },
            dismissTask: { connection, agent, id in try await taskAPI(connection).dismissAgentTask(agent: agent, id: id) },
            machineStats: { try await client($0, timeout: machineStatsTimeout).machineStats() },
            setPush: { connection, deviceID, registration in try await client(connection).registerPush(deviceID: deviceID, registration) },
            deletePush: { connection, deviceID in try await client(connection).unregisterPush(deviceID: deviceID) },
            moveHosts: { connection in
                await LeoMoveDestinations.load { try await hosts(connection).collection("hosts").items.map(\.name) }
            },
            move: { connection, agent, request in
                try await LeoAgentMover(client: client(connection)).run(agent, request)
            },
            sectionLayout: { try await client($0).fetchLayout() },
            putSectionLayout: { connection, baseRev, sections in
                try await client(connection).putLayout(baseRev: baseRev, sections: sections)
            }
        )
    }
}

extension DependencyValues {
    public var daemonClient: DaemonClient {
        get { self[DaemonClient.self] }
        set { self[DaemonClient.self] = newValue }
    }
}
