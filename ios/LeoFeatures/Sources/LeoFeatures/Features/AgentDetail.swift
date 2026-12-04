import ComposableArchitecture
import Foundation
import LeoKit

/// One agent: its live state, and the control actions. Stop, restart,
/// interrupt and environment switches are confirmed first. Pushes the
/// agent's terminal.
@Reducer
public struct AgentDetail {
    @Reducer
    public enum Destination {
        case browser(AgentBrowser)
        case terminal(Terminal)
    }

    /// Identified by agent, so replacing the selection with another agent
    /// cancels everything the previous one was running (its terminal).
    @ObservableState
    public struct State: Equatable, Identifiable {
        public var daemon: PairedDaemon
        public let agentName: String
        /// Kept live by the parent from `Fleet`; nil once the agent is gone.
        public var agent: Agent?
        public var connection: ConnectionStatus
        public var inFlight: AgentCommand?
        /// The prompt box and control verbs (B-496).
        public var control = AgentControl()
        public var isLoadingEnvironments = false
        /// What the Move section offers; kept live by the parent from the daemon's features and hosts.
        public var moves = MoveAvailability.unsupported
        /// The daemon advertises `client_tools`; kept live by the parent.
        public var supportsBrowser = false
        /// Settings > Agent browser on this iPhone.
        @Shared(.agentBrowserEnabled) public var isBrowserEnabled
        /// The fleet's progress clock, kept live by the parent; task text reads this.
        public var progressClock = Date(timeIntervalSince1970: 0)
        @Presents public var alert: AlertState<Never>?
        @Presents public var confirmation: ConfirmationDialogState<Action.Confirmation>?
        @Presents public var destination: Destination.State?

        public init(daemon: PairedDaemon, agent: Agent, connection: ConnectionStatus) {
            self.daemon = daemon
            agentName = agent.name
            self.agent = agent
            self.connection = connection
        }

        public var ref: AgentRef { AgentRef(daemonID: daemon.id, name: agentName) }
        /// What the user sees for this agent; `agentName` stays the identifier.
        public var displayName: String { agent?.displayName ?? agentName }
        public var id: AgentRef { ref }
        public var isBusy: Bool { inFlight != nil || isLoadingEnvironments }
        /// The Browser row: only where the daemon can relay browser calls
        /// and the setting lets this iPhone serve them (B-305).
        public var showsBrowser: Bool { supportsBrowser && isBrowserEnabled }
    }

    public enum Action {
        case alert(PresentationAction<Never>)
        /// Pushes the agent's browser (B-305).
        case browserButtonTapped
        /// Opens the agent's chat thread (the parent swaps the selection).
        case chatButtonTapped
        /// Swipe on a failed task: the parent asks the daemon to dismiss it.
        case dismissTaskRequested(String)
        /// Responses carry the agent they were for: the parent swaps the
        /// selection in place, and a late reply must not land on the next.
        case commandFinished(AgentRef, AgentCommand, Result<Void, any Error>)
        case clearButtonTapped
        case compactButtonTapped
        case draftChanged(String)
        /// The daemon's answer to a sent message, for the agent it was sent to.
        case messageFinished(AgentRef, Result<LeoMessageDelivery, any Error>)
        case retryButtonTapped
        case sendTapped
        case confirmation(PresentationAction<Confirmation>)
        case destination(PresentationAction<Destination.Action>)
        case environmentsLoaded(AgentRef, Result<[String], any Error>)
        case interruptButtonTapped
        /// Move, Copy or Duplicate: the parent opens the flow (`AgentMove`).
        case moveRequested(AgentMove.Intent)
        case openInClaudeButtonTapped
        case restartButtonTapped
        case startButtonTapped
        case stopButtonTapped
        case switchEnvironmentButtonTapped
        case terminalButtonTapped

        @CasePathable
        public enum Confirmation: Equatable {
            case perform(AgentCommand)
        }
    }

    public static let claudeCodeURL = URL(string: "https://claude.ai/code")!

    @Dependency(\.daemonClient) var daemonClient
    @Dependency(\.openURL) var openURL
    @Dependency(\.secrets) var secrets

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .alert, .chatButtonTapped, .dismissTaskRequested, .moveRequested:
                return .none

            case .draftChanged, .sendTapped, .compactButtonTapped, .clearButtonTapped, .retryButtonTapped:
                return reduceControl(action, state: &state)

            case .commandFinished(let ref, _, _), .environmentsLoaded(let ref, _), .messageFinished(let ref, _):
                guard ref == state.ref else { return .none }
                return respond(to: action, state: &state)

            case .confirmation(.presented(.perform(let command))):
                return perform(command, state: &state)

            case .confirmation, .destination:
                return .none

            case .browserButtonTapped:
                guard state.showsBrowser else { return .none }
                state.destination = .browser(AgentBrowser.State(agent: state.ref, machineName: state.daemon.name, displayName: state.displayName))
                return .none
            case .terminalButtonTapped:
                let isRunning = state.agent?.canOpenTerminal ?? false
                state.destination = .terminal(Terminal.State(daemon: state.daemon, agentName: state.agentName, isAgentRunning: isRunning, displayName: state.displayName))
                return .none

            case .interruptButtonTapped:
                guard state.canInterrupt else { return .none }
                state.confirmation = Self.confirmation(for: .interrupt, agent: state.displayName)
                return .none

            case .openInClaudeButtonTapped:
                let openURL = openURL
                return .run { _ in await openURL(Self.claudeCodeURL) }

            case .restartButtonTapped:
                state.confirmation = Self.confirmation(for: .restart, agent: state.displayName)
                return .none

            case .startButtonTapped:
                return perform(.start, state: &state)

            case .stopButtonTapped:
                state.confirmation = Self.confirmation(for: .stop, agent: state.displayName)
                return .none

            case .switchEnvironmentButtonTapped:
                guard !state.isBusy else { return .none }
                state.isLoadingEnvironments = true
                let (ref, daemon, daemonClient, secrets) = (state.ref, state.daemon, daemonClient, secrets)
                return .run { send in
                    await send(.environmentsLoaded(ref, Result {
                        try await daemonClient.environmentNames(try Self.connection(daemon, secrets: secrets))
                    }))
                }
            }
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$confirmation, action: \.confirmation)
        .ifLet(\.$destination, action: \.destination)
    }

    private func respond(to action: Action, state: inout State) -> Effect<Action> {
        switch action {
        case .messageFinished:
            return reduceControl(action, state: &state)
        case .commandFinished(_, let command, let result):
            if state.inFlight == command { state.inFlight = nil }
            if let verb = command.controlVerb {
                finishControl(verb, result, state: &state)
            } else if case .failure(let error) = result {
                state.alert = Self.failureAlert("Couldn't \(command.verb) \(state.displayName)", error)
            }
        case .environmentsLoaded(_, .success(let names)):
            state.isLoadingEnvironments = false
            state.confirmation = Self.environmentPicker(names: names, current: state.agent?.environments, agent: state.displayName)
        case .environmentsLoaded(_, .failure(let error)):
            state.isLoadingEnvironments = false
            state.alert = Self.failureAlert("Couldn't Load Environments", error)
        default:
            break
        }
        return .none
    }

    func perform(_ command: AgentCommand, state: inout State) -> Effect<Action> {
        guard state.inFlight == nil, admit(command, state: &state) else { return .none }
        state.inFlight = command
        let (ref, daemon, name, daemonClient, secrets) = (state.ref, state.daemon, state.agentName, daemonClient, secrets)
        return .run { send in
            await send(.commandFinished(ref, command, Result {
                try await daemonClient.perform(try Self.connection(daemon, secrets: secrets), name, command)
            }))
        }
    }

    static func connection(_ daemon: PairedDaemon, secrets: SecretsClient) throws -> DaemonConnection {
        guard let saved = try secrets.load(daemon.id) else { throw MissingToken(daemonName: daemon.name) }
        return DaemonConnection(daemon: daemon, secrets: saved)
    }

    static func confirmation(for command: AgentCommand, agent: String) -> ConfirmationDialogState<Action.Confirmation> {
        let (title, message): (String, String) = switch command {
        case .stop: ("Stop \(agent)?", "The agent stops and stays stopped until you start it again.")
        case .restart: ("Restart \(agent)?", "The agent restarts and resumes its conversation.")
        case .interrupt: ("Interrupt \(agent)?", "The agent's current turn is cancelled.")
        case .clear: (LeoControlCopy.clearTitle(agent: agent), LeoControlCopy.clearDetail)
        case .compact, .start, .setEnvironments: ("\(command.verb) \(agent)?", "")
        }
        return ConfirmationDialogState(titleVisibility: .visible) {
            TextState(title)
        } actions: {
            ButtonState(role: .destructive, action: .perform(command)) { TextState(command.verb) }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState(message)
        }
    }

    static func environmentPicker(names: [String], current: LeoAgentEnvironments?, agent: String) -> ConfirmationDialogState<Action.Confirmation> {
        let isDefault = current.map { !$0.isOverride } ?? false
        let selected = current.flatMap { $0.isOverride && $0.names.count == 1 ? $0.names[0] : nil }
        return ConfirmationDialogState(titleVisibility: .visible) {
            TextState("Switch Environment")
        } actions: {
            for name in names {
                ButtonState(action: .perform(.setEnvironments([name]))) {
                    TextState(name == selected ? "\(name) (current)" : name)
                }
            }
            ButtonState(action: .perform(.setEnvironments([]))) {
                TextState(isDefault ? "Template Default (current)" : "Template Default")
            }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("\(agent) restarts in the chosen environment and resumes its conversation.")
        }
    }

    private static func failureAlert(_ title: String, _ error: any Error) -> AlertState<Never> {
        AlertState {
            TextState(title)
        } actions: {
            ButtonState(role: .cancel) { TextState("OK") }
        } message: {
            TextState(error.localizedDescription)
        }
    }
}

struct MissingToken: LocalizedError {
    let daemonName: String
    var errorDescription: String? { "No saved token for \(daemonName). Pair it again." }
}

extension AgentCommand {
    var verb: String {
        switch self {
        case .compact: "Compact"
        case .clear: "Clear"
        case .interrupt: "Interrupt"
        case .restart: "Restart"
        case .setEnvironments: "Switch Environment for"
        case .start: "Start"
        case .stop: "Stop"
        }
    }
}

extension AgentDetail.Destination.State: Equatable {}
