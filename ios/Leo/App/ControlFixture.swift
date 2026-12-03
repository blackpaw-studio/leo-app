#if DEBUG
import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit

/// One machine whose daemon advertises `agent_control` and one working agent,
/// zeus (`-controlFixture`), for the prompt box and control screenshots (B-496).
///
/// Launch args: `-controlDetail` opens zeus's detail; `-controlDenied` makes
/// every control verb answer 403; `-controlQueued` makes a message queue
/// (a 202); `-controlNoFeature` leaves `agent_control` out of the daemon's hello.
enum ControlFixture {
    static var isRequested: Bool { arguments.contains("-controlFixture") }

    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    private static let daemon = PairedDaemon(
        id: "fixture-control", name: "Dionysus", baseURL: URL(string: "https://dionysus.lan")!, urls: [],
        deviceID: "fixture-device", pairedAt: Date(timeIntervalSince1970: 0)
    )

    private static let forbidden = LeoDaemonError.daemon(code: "forbidden", message: "operator token required", matches: [])

    static func prepare(_ values: inout DependencyValues) {
        let features = arguments.contains("-controlNoFeature") ? ["config_api"] : ["agent_control", "config_api"]
        let (isDenied, isQueued) = (arguments.contains("-controlDenied"), arguments.contains("-controlQueued"))
        values.pairedDaemons.load = { [daemon] in [daemon] }
        values.pairedDaemons.save = { _ in }
        values.secrets.load = { _ in DaemonSecrets(token: "fixture") }
        values.daemonClient.events = { _ in
            AsyncThrowingStream {
                $0.yield(.hello(seq: 1, at: nil, version: "0.92.2", serverTime: nil, bootID: "fixture", features: features))
            }
        }
        values.daemonClient.fetchState = { _ in
            LeoObservedState(agents: [
                LeoObservedAgent(
                    name: "zeus", status: .running, activity: .working, currentAction: nil, lastActivityAt: nil, attention: nil,
                    startedAt: nil, template: "coding", harness: "claude",
                    appearance: LeoAgentAppearance(emoji: "⚡️", color: nil, emojiSource: .manual)
                ),
            ])
        }
        values.daemonClient.sendMessage = { _, _, _ in
            if isDenied { throw forbidden }
            return isQueued ? .queued : .delivered(transport: "fixture")
        }
        values.daemonClient.perform = { _, _, _ in
            if isDenied { throw forbidden }
        }
        values.pushClient.authorization = { .denied }
        values.chatClient.threads = { _ in [LeoChatThread(agent: "zeus")] }
        values.chatClient.messages = { _, _, _ in LeoChatPage(messages: [], hasMore: false) }
        values.chatClient.markRead = { _, _, _ in }
    }

    @MainActor static func open(_ store: StoreOf<AppFeature>) {
        guard arguments.contains("-controlDetail") else { return }
        let ref = AgentRef(daemonID: daemon.id, name: "zeus")
        Task { @MainActor in
            // Once the fleet has the agent: an action sent earlier is ignored.
            while store.fleet.agent(ref) == nil { try? await Task.sleep(for: .milliseconds(50)) }
            store.send(.notificationOpened(ref))
        }
    }
}
#endif
