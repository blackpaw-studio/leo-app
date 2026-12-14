import AppKit
import Combine
import Foundation
import LeoKit

/// The toasts on screen, with the timer that expires them. Views read
/// `visible`; everything else (announcing, opening a target) is injected so
/// the center needs no window or accessibility server in a test.
@MainActor final class LeoToastCenter: ObservableObject {
    @Published private(set) var stack = LeoToastStack()

    private let uptime: () -> TimeInterval
    private let sleep: (TimeInterval) async throws -> Void
    private let announce: (String) -> Void
    private let open: (LeoToastTarget) -> Void
    private let openInbox: () -> Void
    private var timer: Task<Void, Never>?

    init(
        uptime: @escaping () -> TimeInterval,
        sleep: @escaping (TimeInterval) async throws -> Void,
        announce: @escaping (String) -> Void,
        open: @escaping (LeoToastTarget) -> Void,
        openInbox: @escaping () -> Void = {}
    ) {
        self.uptime = uptime
        self.sleep = sleep
        self.announce = announce
        self.open = open
        self.openInbox = openInbox
    }

    var visible: [LeoToast] { stack.visible }
    var overflowCount: Int { stack.overflowCount }

    func post(_ toast: LeoToast) {
        stack.push(toast, now: uptime())
        announce("\(toast.title), \(toast.line)")
        rearm()
    }

    /// A click on a toast: open what it is about, then dismiss it.
    func activate(_ id: LeoToast.ID) {
        guard let toast = visible.first(where: { $0.id == id }) else { return }
        open(toast.target)
        dismiss(id: id)
    }

    /// A click on the "+N more" row.
    func activateOverflow() { openInbox() }

    func dismiss(id: LeoToast.ID) {
        stack.dismiss(id: id)
        rearm()
    }

    /// The user is looking at `target` now (focused it, or opened its chat).
    func dismiss(target: LeoToastTarget) {
        stack.dismiss(target: target)
        rearm()
    }

    /// `target`'s toast of `kind` no longer applies.
    func dismiss(target: LeoToastTarget, kind: LeoToast.Kind) {
        stack.dismiss(target: target, kind: kind)
        rearm()
    }

    /// After a baseline for `host`: drops needs-input toasts for agents no longer waiting.
    func dismissNeedsInput(on host: LeoHostID, exceptWaiting waiting: Set<String>) {
        stack.dismissNeedsInput(on: host, exceptWaiting: waiting)
        rearm()
    }

    /// After a list of `host`'s agents: drops every toast of an agent that no longer exists.
    func dismissAgents(on host: LeoHostID, exceptListed listed: Set<String>) {
        stack.dismissAgents(on: host, exceptListed: listed)
        rearm()
    }

    func setHovering(id: LeoToast.ID, _ isHovering: Bool) {
        stack.setHovering(id: id, isHovering, now: uptime())
        rearm()
    }

    /// Production: VoiceOver reads each new toast aloud.
    static func accessibilityAnnouncer() -> (String) -> Void {
        { text in
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    // MARK: Timer

    private func rearm() {
        timer?.cancel()
        timer = nil
        guard let deadline = stack.nextDeadline else { return }
        let wait = sleep
        let delay = max(deadline - uptime(), 0)
        timer = Task { [weak self] in
            do { try await wait(delay) } catch { return }
            self?.expire()
        }
    }

    private func expire() {
        stack.tick(now: uptime())
        rearm()
    }
}
