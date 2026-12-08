import Foundation
import LeoKit

/// The clock the reload presentation runs on: the highlight's fade and the
/// annotation's age. Tests move it by hand.
struct LeoReloadClock {
    var now: @Sendable () -> Date
    var sleep: @Sendable (Duration) async throws -> Void

    static let live = LeoReloadClock(now: { Date() }, sleep: { try await Task.sleep(for: $0) })
}

/// Who the editor says changed a file (plan decision 12): the row's agent,
/// the presumed writer, or -- on a row that isn't an agent's -- the machine.
struct LeoAgentEditLabel: Equatable {
    /// The agent's display name; nil for a row that isn't an agent's.
    let agent: String?
    /// "This Mac", or the remote machine's name.
    let machine: String

    init(agent: String?, machine: String) {
        self.agent = agent
        self.machine = machine
    }

    init(agent: String?, host: LeoHostID) {
        self.init(agent: agent, machine: host == .local ? "This Mac" : host.displayName)
    }

    /// The name an annotation carries.
    var writer: String { agent ?? machine }

    /// What follows "Reloaded ·" in the notice; nil `changedLines` when the
    /// count isn't known (a huge file, a diff past the cap).
    func reloadSummary(changedLines: Int?) -> String {
        guard let agent else {
            return "This file changed on \(machine)" + (changedLines.map { " · \(Self.lines($0))" } ?? "")
        }
        return changedLines.map { "\(agent) changed \(Self.lines($0))" } ?? "\(agent) changed this file"
    }

    /// The conflict banner's bold lead (06b).
    var conflictLead: String {
        agent.map { "\($0) changed this file on \(machine)" } ?? "This file changed on \(machine)"
    }

    /// The conflict banner (06b): the buffer has unsaved edits.
    var conflictText: String { "\(conflictLead) while you have unsaved edits. Saving is paused." }

    /// The deleted banner.
    var deletedText: String {
        agent.map { "\($0) deleted this file" } ?? "This file was deleted on \(machine)"
    }

    /// Under the banner when Keep Mine (or Restore) met a newer change.
    var changedAgainText: String {
        agent.map { "\($0) changed this file again. Nothing was written." } ?? "This file changed again on \(machine). Nothing was written."
    }

    /// The resolve view's row when the file changed again while it was open.
    var mergeChangedAgainText: String {
        agent.map { "\($0) changed the file again" } ?? "This file changed again on \(machine)"
    }

    /// The title of Show Agent's Version's view.
    func versionTitle(fileName: String) -> String {
        guard let agent else { return "Version of \(fileName) on \(machine)" }
        return "\(agent)\u{2019}s version of \(fileName)"
    }

    /// The title of Show Change's view.
    func changeTitle(fileName: String) -> String {
        guard let agent else { return "Change to \(fileName) on \(machine)" }
        return "\(agent)\u{2019}s change to \(fileName)"
    }

    /// `✦ <writer> · 2m ago`.
    static func annotationText(writer: String, age: TimeInterval) -> String {
        "\u{2726} \(writer) · \(ageText(age))"
    }

    static func ageText(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(seconds, 0) / 60)
        switch minutes {
        case 0: return "just now"
        case ..<60: return "\(minutes)m ago"
        case ..<(60 * 24): return "\(minutes / 60)h ago"
        default: return "\(minutes / (60 * 24))d ago"
        }
    }

    private static func lines(_ count: Int) -> String {
        count == 1 ? "1 line" : "\(count) lines"
    }
}
