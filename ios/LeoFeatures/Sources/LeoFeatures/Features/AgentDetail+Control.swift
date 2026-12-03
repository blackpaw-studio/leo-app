import ComposableArchitecture
import Foundation
import LeoKit

/// The prompt box and the control verbs on the agent detail screen (B-496;
/// the iOS half of B-262). Shared rules live in LeoKit
/// (`LeoAgentControlAvailability`, `LeoControlCopy`); this is the screen's state.
public struct AgentControl: Equatable, Sendable {
    /// What the last control verb reported: a refusal, or a quiet note.
    public enum Feedback: Equatable, Sendable {
        case error(String)
        case notice(String)
    }

    public var draft = ""
    public var isSending = false
    public var feedback: Feedback?
    /// The daemon refused the token (401/403): controls stay off until a
    /// manual Retry, with no automatic re-probe.
    public var isDenied = false
    /// The daemon advertises `agent_control`; kept live by the parent.
    public var supportsControl = false

    public init() {}
}

extension AgentCommand {
    /// The control verb a command is, nil for start, stop, restart and environments.
    var controlVerb: LeoControlVerb? {
        switch self {
        case .interrupt: .interrupt
        case .compact: .compact
        case .clear: .clear
        case .restart, .setEnvironments, .start, .stop: nil
        }
    }
}

extension AgentDetail.State {
    /// What Compact, Clear and the prompt box may do now. Everything waits for
    /// a start, stop, restart or environment switch in flight.
    public var controlAvailability: LeoAgentControlAvailability {
        let commandVerb = inFlight.flatMap(\.controlVerb)
        if (inFlight != nil && commandVerb == nil) || isLoadingEnvironments { return .none }
        return LeoAgentControlAvailability(
            features: LeoDaemonFeatures(control.supportsControl ? [LeoDaemonFeatures.Feature.agentControl.rawValue] : []),
            isDenied: control.isDenied, status: agent?.status, activity: agent?.activity ?? .unknown,
            isMoved: agent?.isMoved ?? true, inFlight: control.isSending ? .message : commandVerb
        )
    }

    /// The prompt box shows wherever the daemon takes messages for an agent living here.
    public var showsPrompt: Bool { control.supportsControl && agent?.isMoved == false }

    public var canSend: Bool {
        controlAvailability.canMessage && !control.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Interrupt ships without `agent_control`, so it is not gated on it: only
    /// on a denial or another action in flight.
    public var canInterrupt: Bool {
        (agent?.availableCommands.contains(.interrupt) ?? false) && !control.isDenied && !isBusy && !control.isSending
    }

    /// The line under the prompt box: the denial, else the last verb's report.
    public var controlFeedback: AgentControl.Feedback? {
        control.isDenied ? .error(LeoControlCopy.deniedMessage) : control.feedback
    }
}

extension AgentDetail {
    func reduceControl(_ action: Action, state: inout State) -> Effect<Action> {
        switch action {
        case .draftChanged(let text):
            state.control.draft = text
            state.control.feedback = nil
        case .sendTapped:
            guard state.canSend else { return .none }
            state.control.isSending = true
            state.control.feedback = nil
            return send(state.control.draft.trimmingCharacters(in: .whitespacesAndNewlines), state: state)
        case .messageFinished(_, let result):
            state.control.isSending = false
            switch result {
            case .success(let delivery):
                state.control.draft = ""
                state.control.feedback = .notice(LeoControlCopy.notice(for: delivery))
            case .failure(let error):
                fail(error, state: &state)
            }
        case .compactButtonTapped:
            guard state.controlAvailability.canCompact else { return .none }
            return perform(.compact, state: &state)
        case .clearButtonTapped:
            guard state.controlAvailability.canClear else { return .none }
            state.confirmation = Self.confirmation(for: .clear, agent: state.displayName)
        case .retryButtonTapped:
            state.control.isDenied = false
            state.control.feedback = nil
        default:
            break
        }
        return .none
    }

    /// A control command's answer: inline, never an alert.
    func finishControl(_ verb: LeoControlVerb, _ result: Result<Void, any Error>, state: inout State) {
        switch result {
        case .success: state.control.feedback = .notice(LeoControlCopy.completedNotice(verb))
        case .failure(let error): fail(error, state: &state)
        }
    }

    /// Whether a confirmed control command may run now. A denial that landed
    /// while its confirmation was up is reported rather than dropped.
    func admit(_ command: AgentCommand, state: inout State) -> Bool {
        guard command.controlVerb != nil else { return true }
        guard !state.control.isDenied else {
            state.control.feedback = .error(LeoControlCopy.deniedMessage)
            return false
        }
        state.control.feedback = nil
        return true
    }

    private func fail(_ error: any Error, state: inout State) {
        if (error as? LeoDaemonError)?.isControlDenial == true {
            state.control.isDenied = true
            state.control.feedback = .error(LeoControlCopy.deniedMessage)
        } else {
            state.control.feedback = .error(error.localizedDescription)
        }
    }

    private func send(_ text: String, state: State) -> Effect<Action> {
        let (ref, daemon, name, daemonClient, secrets) = (state.ref, state.daemon, state.agentName, daemonClient, secrets)
        return .run { send in
            await send(.messageFinished(ref, Result {
                try await daemonClient.sendMessage(try Self.connection(daemon, secrets: secrets), name, text)
            }))
        }
    }
}
