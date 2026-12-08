#if DEBUG
import AppKit
import Foundation
import OSLog
import LeoKit

enum LeoAgentEditFixtureError: Error, Equatable, CustomStringConvertible {
    case invalidSpec(String)
    case invalidStep(String)

    var description: String {
        switch self {
        case .invalidSpec(let reason): "LEO_AGENT_EDIT_FIXTURE ignored: \(reason)"
        case .invalidStep(let reason): "agent-edit fixture step ignored: \(reason)"
        }
    }
}

/// `LEO_AGENT_EDIT_FIXTURE=<host>:<abs path>?row=<agent>`: the file to open
/// in the scratch row's editor. `host` is `local` or a machine's name.
struct LeoAgentEditFixtureSpec: Equatable {
    var host: LeoHostID
    var path: String
    var row: String?

    private static let rowSeparator = "?row="

    static func parse(_ text: String) -> Result<Self, LeoAgentEditFixtureError> {
        guard let colon = text.firstIndex(of: ":") else {
            return .failure(.invalidSpec("\"\(text)\" is not <host>:<abs path>[?row=<agent>]"))
        }
        let hostName = String(text[..<colon])
        var path = String(text[text.index(after: colon)...])
        var row: String?
        if let range = path.range(of: rowSeparator, options: .backwards) {
            row = String(path[range.upperBound...])
            path = String(path[..<range.lowerBound])
        }
        guard !hostName.isEmpty else { return .failure(.invalidSpec("\"\(text)\" names no host")) }
        guard path.hasPrefix("/"), path.count > 1 else {
            return .failure(.invalidSpec("\"\(path)\" is not an absolute path"))
        }
        let host: LeoHostID = hostName == "local" ? .local : .remote(hostName)
        return .success(Self(host: host, path: path, row: row?.isEmpty == false ? row : nil))
    }

    static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Self? {
        guard let text = environment[LeoAgentEditFixture.environmentKey] else { return nil }
        switch parse(text) {
        case .success(let spec): return spec
        case .failure(let error):
            LeoAgentEditFixture.logger.error("\(error.description, privacy: .public)")
            return nil
        }
    }
}

/// One thing the capture script asks the fixture to do.
enum LeoAgentEditFixtureStep: Equatable {
    /// Sets 1-based `line` of the buffer to `text`, as a user edit.
    case edit(line: Int, text: String)
    /// The ⌘S action.
    case save
    /// Opens the resolve view (step 9) for the open file.
    case compare
    /// Takes `side` for the resolve view's first unresolved conflict, as its arrow does.
    case choose(LeoMergeSession.Side)
    /// Disables or enables the spec's machine through the registry.
    case machine(isEnabled: Bool)

    static func parse(_ text: String) -> Result<Self, LeoAgentEditFixtureError> {
        let parts = text.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        switch (parts[0], parts.count) {
        case ("save", 1): return .success(.save)
        case ("compare", 1): return .success(.compare)
        case ("choose", 2) where parts[1] == "agents": return .success(.choose(.theirs))
        case ("choose", 2) where parts[1] == "mine": return .success(.choose(.mine))
        case ("machine", 2) where parts[1] == "off": return .success(.machine(isEnabled: false))
        case ("machine", 2) where parts[1] == "on": return .success(.machine(isEnabled: true))
        case ("edit", 3):
            guard let line = Int(parts[1]), line >= 1 else {
                return .failure(.invalidStep("\"\(text)\": the line must be a number from 1"))
            }
            return .success(.edit(line: line, text: parts[2]))
        default:
            return .failure(.invalidStep("\"\(text)\" is not edit:<line>:<text>, save, compare, choose:agents|mine or machine:off|on"))
        }
    }

    /// `text` with 1-based `line` replaced, or nil when the file has no such line.
    static func replacingLine(_ line: Int, in text: String, with replacement: String) -> String? {
        // Not `split`: Swift reads "\r\n" as one Character, which "\n" never matches.
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(line - 1) else { return nil }
        // A CRLF file keeps its \r on the replaced line.
        lines[line - 1] = replacement + (lines[line - 1].hasSuffix("\r") ? "\r" : "")
        return lines.joined(separator: "\n")
    }
}

/// DEBUG builds only: opens the file named by `LEO_AGENT_EDIT_FIXTURE` in a
/// scratch row's editor once the first window is up, then runs the steps
/// `agent-edit-step.sh` posts as distributed notifications -- buffer edits,
/// saves and machine enable/disable through the app's own paths -- so the
/// agent-edit merge can be captured with nothing typed into the app.
@MainActor final class LeoAgentEditFixture {
    static let environmentKey = "LEO_AGENT_EDIT_FIXTURE"
    /// Posted with the step text (`edit:3:hello`) as the notification's object.
    static let stepNotification = Notification.Name("studio.blackpaw.leo.agent-edit-fixture.step")
    nonisolated static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    /// How long `row=` waits for the agent list: 50 tries, 100 ms apart.
    static let rowWaitAttempts = 50
    static let rowWaitInterval: Duration = .milliseconds(100)

    /// Calls `find` until it returns a value; sleeps `interval` between up to
    /// `attempts` tries. Nil when it never does.
    static func waitFor<T>(
        attempts: Int, interval: Duration, sleep: (Duration) async throws -> Void, find: () -> T?
    ) async -> T? {
        for attempt in 0..<attempts {
            if let found = find() { return found }
            if attempt < attempts - 1 { try? await sleep(interval) }
        }
        return nil
    }

    /// What `compare` does; the editor pane registers it once the resolve
    /// view exists (step 9). Until then `compare` only logs.
    var compareHandler: (@MainActor () -> Void)?

    private var pending: LeoAgentEditFixtureSpec?
    private var receiver: StepReceiver?

    init(spec: LeoAgentEditFixtureSpec? = LeoAgentEditFixtureSpec.fromEnvironment()) {
        pending = spec
    }

    /// The first window's session is up: hands the spec to `start` once.
    func windowCameUp(start: (LeoAgentEditFixtureSpec) -> Void) {
        guard let spec = pending else { return }
        pending = nil
        start(spec)
    }

    /// Runs each posted step through `perform` until the fixture goes.
    /// Delivered immediately: a debug app behind the prod Leo would otherwise
    /// have steps held back or coalesced.
    func observeSteps(perform: @escaping @MainActor (LeoAgentEditFixtureStep) -> Void) {
        let receiver = StepReceiver(perform: perform)
        DistributedNotificationCenter.default().addObserver(
            receiver, selector: #selector(StepReceiver.received(_:)),
            name: Self.stepNotification, object: nil, suspensionBehavior: .deliverImmediately
        )
        self.receiver = receiver
    }

    /// The notification's object is `<sequence>|<step>` (the sequence makes
    /// two identical steps distinct, so neither is coalesced); a bare step is
    /// accepted too.
    nonisolated static func stepText(fromNotificationObject object: String) -> String {
        guard let bar = object.firstIndex(of: "|"), object[..<bar].allSatisfy(\.isNumber), bar != object.startIndex else { return object }
        return String(object[object.index(after: bar)...])
    }

    private final class StepReceiver: NSObject {
        private let perform: @MainActor (LeoAgentEditFixtureStep) -> Void

        init(perform: @escaping @MainActor (LeoAgentEditFixtureStep) -> Void) {
            self.perform = perform
        }

        deinit { DistributedNotificationCenter.default().removeObserver(self) }

        @objc func received(_ note: Notification) {
            let text = LeoAgentEditFixture.stepText(fromNotificationObject: note.object as? String ?? "")
            let perform = perform
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    switch LeoAgentEditFixtureStep.parse(text) {
                    case .success(let step): perform(step)
                    case .failure(let error): LeoAgentEditFixture.logger.error("\(error.description, privacy: .public)")
                    }
                }
            }
        }
    }

    func compare() {
        guard let compareHandler else {
            Self.logger.info("agent-edit fixture: compare ignored, the resolve view isn't wired yet")
            return
        }
        compareHandler()
    }
}

extension LeoRuntime {
    /// Opens the fixture file in the spec's row and starts taking steps.
    func startAgentEditFixture(
        _ spec: LeoAgentEditFixtureSpec, fixture: LeoAgentEditFixture,
        in session: LeoWindowSession, controller: TerminalController
    ) async {
        if let name = spec.row { await activateRow(named: name, on: spec.host, in: session) }
        let local: (@MainActor (LeoHostID) throws -> any LeoFileAccess)? = spec.host == .local ? { _ in LeoFileAccessor.local() } : nil
        do {
            try await session.editor.open(LeoEditorFileID(host: spec.host, path: spec.path), access: local)
        } catch {
            LeoEditorAlerts.presentError(error, on: controller.window)
            return
        }
        fixture.compareHandler = { [weak session] in session?.editor.selected?.requestCompare() }
        fixture.observeSteps { [weak self, weak session, weak controller] step in
            guard let self, let session, let controller else { return }
            self.performAgentEditStep(step, spec: spec, fixture: fixture, session: session, controller: controller)
        }
    }

    /// Waits for the daemon's agent list (the window is up before the first
    /// snapshot lands), then shows `name`'s row on the file's machine the way the Changes fixture
    /// does, without selecting it: a selection would attach, and the attach
    /// resolves the production daemon.
    private func activateRow(named name: String, on host: LeoHostID, in session: LeoWindowSession) async {
        let row = await LeoAgentEditFixture.waitFor(
            attempts: LeoAgentEditFixture.rowWaitAttempts, interval: LeoAgentEditFixture.rowWaitInterval,
            sleep: { try await Task.sleep(for: $0) },
            find: { [weak self] in self?.model.rows.first { $0.name == name && $0.host == host } }
        )
        guard let row else {
            LeoAgentEditFixture.logger.error("agent-edit fixture: no row named \(name, privacy: .public); using the active one")
            return
        }
        let key = LeoRowKey.agent(host: row.host, name: row.name, dispatchID: nil)
        session.panes.activate(key)
        await session.panes.pane(for: key).browser.open(LeoEditorAgentContext(host: row.host, name: row.name, workspace: row.workspace))
    }

    private func performAgentEditStep(
        _ step: LeoAgentEditFixtureStep, spec: LeoAgentEditFixtureSpec, fixture: LeoAgentEditFixture,
        session: LeoWindowSession, controller: TerminalController
    ) {
        let log = LeoAgentEditFixture.logger
        switch step {
        case .edit(let line, let text):
            guard let pane = session.editor.selected, let document = pane.document,
                  let edited = LeoAgentEditFixtureStep.replacingLine(line, in: document.text, with: text) else {
                log.error("agent-edit fixture: edit ignored, no open file with line \(line)")
                return
            }
            pane.edit(edited, revision: document.contentRevision)
        case .save: controller.saveDocument(nil)
        case .compare: fixture.compare()
        case .choose(let side): session.editor.selected?.requestMergeChoice(side)
        case .machine(let isEnabled):
            guard spec.host != .local else {
                log.error("agent-edit fixture: machine step ignored, the fixture file is on This Mac")
                return
            }
            do {
                if try !machines.setEnabled(spec.host, isEnabled) {
                    let reason = machines.configuration(for: spec.host) == nil ? "no such machine" : "already \(isEnabled ? "enabled" : "disabled")"
                    log.error("agent-edit fixture: machine step changed nothing for \(spec.host.displayName, privacy: .public): \(reason, privacy: .public)")
                }
            } catch {
                log.error("agent-edit fixture: machine step failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

private extension LeoRowKey {
    var agentName: String? {
        guard case .agent(_, let name, _) = self else { return nil }
        return name
    }
}
#endif
