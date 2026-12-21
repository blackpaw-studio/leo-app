import Foundation
import LeoKit

/// One request against a chat prompt, shared by the chat pane and the
/// inbox so an answer reaches the agent the same way from either: the
/// daemon's copy (or none), a prompt that settled meanwhile (409), or a
/// refusal with the daemon's reason. Drafts and what to show stay with
/// each caller.
enum LeoChatAnswering {
    enum Outcome: Equatable {
        /// The request landed; the daemon's copy of the prompt, if it sent one.
        case answered(LeoChatMessage?)
        /// The prompt was already answered, expired or withdrawn.
        case settled
        /// Refused or failed; `localizedDescription` of the error.
        case failed(String)
    }

    /// What an operator-credentialed answer needs: the machine, whether this
    /// card (a denied action) needs this Mac paired first, and the coordinator.
    struct Approval {
        let host: LeoHostID
        let needsCredential: Bool
        let pairing: LeoDevicePairingCoordinator

        /// Nil without a coordinator (a runtime built for tests).
        init?(host: LeoHostID, message: LeoChatMessage, pairing: LeoDevicePairingCoordinator?) {
            guard let pairing else { return nil }
            self.host = host
            needsCredential = message.isDeniedAction
            self.pairing = pairing
        }
    }

    /// Runs `request`, mapping a 409 to `.settled` and any other error to `.failed`. With an
    /// `approval` the request is wrapped in the pairing handshake: pair first when the card needs
    /// a credential, and re-pair once if the daemon rejects the token. A pairing error reads as
    /// its own sentence ("Too many pairing attempts, …").
    static func perform(approval: Approval? = nil, _ request: () async throws -> LeoChatMessage?) async -> Outcome {
        do {
            guard let approval else { return .answered(try await request()) }
            return .answered(try await LeoOperatorAnswer.run(
                host: approval.host, needsCredential: approval.needsCredential, pairing: approval.pairing, request
            ))
        } catch LeoChatAnswerError.settled {
            return .settled
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    static func answer(
        _ answer: LeoChatAnswer, messageID: String, agent: String, via client: any LeoChatClient, approval: Approval? = nil
    ) async -> Outcome {
        await perform(approval: approval) { try await client.answer(agent: agent, messageID: messageID, answer: answer) }
    }

    static func answerQuestions(
        _ answers: [String: LeoChatAnswer], messageID: String, agent: String, via client: any LeoChatClient
    ) async -> Outcome {
        await perform { try await client.answerQuestions(agent: agent, messageID: messageID, answers: answers) }
    }

    static func dismiss(messageID: String, agent: String, via client: any LeoChatClient) async -> Outcome {
        await perform { try await client.dismiss(agent: agent, messageID: messageID) }
    }
}
