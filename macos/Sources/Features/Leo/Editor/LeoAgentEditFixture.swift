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
    /// Disables or enables the spec's machine through the registry.
    case machine(isEnabled: Bool)

    static func parse(_ text: String) -> Result<Self, LeoAgentEditFixtureError> {
        let parts = text.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        switch (parts[0], parts.count) {
        case ("save", 1): return .success(.save)
        case ("compare", 1): return .success(.compare)
        case ("machine", 2) where parts[1] == "off": return .success(.machine(isEnabled: false))
        case ("machine", 2) where parts[1] == "on": return .success(.machine(isEnabled: true))
        case ("edit", 3):
            guard let line = Int(parts[1]), line >= 1 else {
                return .failure(.invalidStep("\"\(text)\": the line must be a number from 1"))
            }
            return .success(.edit(line: line, text: parts[2]))
        default:
            return .failure(.invalidStep("\"\(text)\" is not edit:<line>:<text>, save, compare or machine:off|on"))
        }
    }

    /// `text` with 1-based `line` replaced, or nil when the file has no such line.
    static func replacingLine(_ line: Int, in text: String, with replacement: String) -> String? {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.indices.contains(line - 1) else { return nil }
        lines[line - 1] = replacement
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

    /// What `compare` does; the editor pane registers it once the resolve
    /// view exists (step 9). Until then `compare` only logs.
    var compareHandler: (@MainActor () -> Void)?

    private var pending: LeoAgentEditFixtureSpec?
    private var observer: NSObjectProtocol?

    init(spec: LeoAgentEditFixtureSpec? = LeoAgentEditFixtureSpec.fromEnvironment()) {
        pending = spec
    }

    deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }

    /// The first window's session is up: hands the spec to `start` once.
    func windowCameUp(start: (LeoAgentEditFixtureSpec) -> Void) {
        guard let spec = pending else { return }
        pending = nil
        start(spec)
    }

    /// Runs each posted step through `perform` until the fixture goes.
    func observeSteps(perform: @escaping @MainActor (LeoAgentEditFixtureStep) -> Void) {
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.stepNotification, object: nil, queue: .main
        ) { note in
            let text = note.object as? String ?? ""
            MainActor.assumeIsolated {
                switch LeoAgentEditFixtureStep.parse(text) {
                case .success(let step): perform(step)
                case .failure(let error): Self.logger.error("\(error.description, privacy: .public)")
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
        if let row = spec.row {
            if let key = session.panes.keys.first(where: { $0.agentName == row }) {
                session.panes.activate(key)
            } else {
                LeoAgentEditFixture.logger.error("agent-edit fixture: no row named \(row, privacy: .public); using the active one")
            }
        }
        let local: (@MainActor (LeoHostID) throws -> any LeoFileAccess)? = spec.host == .local ? { _ in LeoFileAccessor.local() } : nil
        do {
            try await session.editor.open(LeoEditorFileID(host: spec.host, path: spec.path), access: local)
        } catch {
            LeoEditorAlerts.presentError(error, on: controller.window)
            return
        }
        fixture.observeSteps { [weak self, weak session, weak controller] step in
            guard let self, let session, let controller else { return }
            self.performAgentEditStep(step, spec: spec, fixture: fixture, session: session, controller: controller)
        }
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
        case .machine(let isEnabled):
            guard spec.host != .local else {
                log.error("agent-edit fixture: machine step ignored, the fixture file is on This Mac")
                return
            }
            do { try machines.setEnabled(spec.host, isEnabled) } catch {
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
