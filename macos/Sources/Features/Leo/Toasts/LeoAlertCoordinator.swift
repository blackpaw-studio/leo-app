import Foundation
import LeoKit

/// Decides where each agent alert goes: an in-window toast while Leo is in
/// front, a macOS banner while it isn't, nothing for what the user is looking
/// at. Alert sources are attention transitions and chat messages from agents.
@MainActor final class LeoAlertCoordinator {
    /// What the coordinator asks the app about, as closures so a test supplies them.
    struct Context {
        /// Agents ▸ Agent Notifications is on.
        var isEnabled: () -> Bool
        var isLeoFrontmost: () -> Bool
        /// The key window is a Leo agent window on screen, where a toast can appear.
        var canShowToast: () -> Bool
        /// A terminal of the agent has focus in the front window.
        var isAgentFocused: (LeoAgentID) -> Bool
        /// The agent's chat is showing in the key window.
        var isChatVisible: (LeoAgentID) -> Bool
        /// The name the agent's row shows; nil falls back to the raw name.
        var displayName: (LeoAgentID) -> String?
        /// Whether the host still has a live feed.
        var isLive: (LeoHostID) -> Bool
    }

    /// The longest line a chat toast or banner shows.
    static let chatLineLimit = 160

    private let context: Context
    private let toasts: LeoToastCenter
    private let attentionBanners: LeoAttentionController
    private let center: any LeoNotificationPosting
    private let now: () -> Date

    init(
        context: Context, toasts: LeoToastCenter, attentionBanners: LeoAttentionController,
        center: any LeoNotificationPosting, now: @escaping () -> Date = Date.init
    ) {
        self.context = context
        self.toasts = toasts
        self.attentionBanners = attentionBanners
        self.center = center
        self.now = now
    }

    // MARK: Attention

    /// Transitions the reducer marked `shouldNotify` become toasts or banners.
    /// Banners still go through `LeoAttentionController`'s dedupe.
    func attention(_ transitions: [LeoAttentionTransition], displayNames: [LeoAgentRow.ID: String]) async {
        // A prompt that was answered (anywhere), or ended by a finish or an
        // error, takes its toast with it, whatever the routing says about the new state.
        for transition in transitions where transition.from == .needsInput && transition.to != .needsInput {
            toasts.dismiss(target: .agent(transition.id), kind: .needsInput)
        }
        guard context.isEnabled() else { return }
        var banners: [LeoAttentionTransition] = []
        for transition in transitions where transition.shouldNotify && context.isLive(transition.id.host) {
            guard let kind = transition.toastKind,
                  let notification = LeoAttentionNotification(transition, displayName: displayNames[transition.id]) else { continue }
            switch route(for: transition.id, isChatAlert: false) {
            case .none: continue
            case .banner: banners.append(transition)
            case .toast:
                toasts.post(LeoToast(
                    target: .agent(transition.id), kind: kind, title: notification.title, line: notification.body, postedAt: now()))
            }
        }
        guard !banners.isEmpty else { return }
        await attentionBanners.handle(banners, displayNames: displayNames)
    }

    /// A baseline landed for `host` (reconnect, snapshot): a prompt answered
    /// while the feed was down produced no transition, so its toast goes here.
    func baselineApplied(host: LeoHostID, waiting: Set<String>) {
        toasts.dismissNeedsInput(on: host, exceptWaiting: waiting)
    }

    /// The agent list for `host` was fetched: an agent deleted or pruned
    /// while waiting gets no transition, so its toasts go here.
    func agentsListed(host: LeoHostID, names: Set<String>) {
        toasts.dismissAgents(on: host, exceptListed: names)
    }

    // MARK: Chat

    /// A new message from an agent that the daemon would also push (a `leo
    /// client` post included): not a permission or system one, and not an update or resync.
    func chat(_ delivery: LeoChatFeedDelivery) async {
        guard context.isEnabled(), context.isLive(delivery.host),
              case .event(.message(let message)) = delivery.signal, LeoAlertRouting.chatAlertWorthy(message) else { return }
        let agent = LeoAgentID(host: delivery.host, name: message.agent)
        let name = context.displayName(agent)
        let line = Self.line(for: message)
        switch route(for: agent, isChatAlert: true) {
        case .none: return
        case .toast:
            toasts.post(LeoToast(
                target: .chat(agent), kind: .chat, title: "\(name ?? agent.name) · \(agent.host.displayName)", line: line, postedAt: now()))
        case .banner:
            await center.post(LeoChatNotification.make(for: agent, displayName: name, messageID: message.id, line: line))
        }
    }

    // MARK: Looking at it

    /// The user focused `agent`'s terminal: its toasts are moot.
    func agentFocused(_ agent: LeoAgentID) { toasts.dismiss(target: .agent(agent)) }

    /// The user opened `agent`'s chat.
    func chatOpened(_ agent: LeoAgentID) { toasts.dismiss(target: .chat(agent)) }

    /// A banner delivered while Leo is in front shows only when there is no window for a toast.
    func shouldPresentBanner() -> Bool { !context.canShowToast() }

    // MARK: Routing

    private func route(for agent: LeoAgentID, isChatAlert: Bool) -> LeoAlertRoute {
        let isLookingAtIt = isChatAlert ? context.isChatVisible(agent) : context.isAgentFocused(agent)
        return LeoAlertRouting.route(
            isLeoFrontmost: context.isLeoFrontmost(), hasVisibleLeoWindow: context.canShowToast(),
            isTargetFocusedAndVisible: isLookingAtIt)
    }

    /// The first line of the message as plain text, prefixed "<client>: " for a
    /// `leo client` post like the push body; a file or voice note with no text
    /// gets a stock line.
    static func line(for message: LeoChatMessage) -> String {
        let text = bodyLine(for: message)
        return message.senderLabel.map { "\($0): \(text)" } ?? text
    }

    private static func bodyLine(for message: LeoChatMessage) -> String {
        let plain = LeoMarkdownPlainText.plain(message.displayText)
        let first = plain.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        guard let first else {
            switch message.kind {
            case .file: return "Sent a file"
            case .voice: return "Sent a voice message"
            default: return "New message"
            }
        }
        return first.count > chatLineLimit ? String(first.prefix(chatLineLimit)) + "…" : first
    }
}
