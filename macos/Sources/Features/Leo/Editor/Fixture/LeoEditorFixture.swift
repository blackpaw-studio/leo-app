#if DEBUG
import AppKit
import Foundation
import OSLog
import LeoKit

enum LeoEditorFixtureError: Error, Equatable, CustomStringConvertible {
    case invalidSpec(String)
    case invalidStep(String)

    var description: String {
        switch self {
        case .invalidSpec(let reason): "LEO_EDITOR_FIXTURE ignored: \(reason)"
        case .invalidStep(let reason): "editor fixture step ignored: \(reason)"
        }
    }
}

/// `LEO_EDITOR_FIXTURE=<host>:<abs file>?row=<agent>&side=<0|1>`: the file to open in the scratch
/// row's editor, the row to show it on, and which split side (0 or 1) to open it in.
/// `host` is `local` or a machine's name.
struct LeoEditorFixtureSpec: Equatable {
    var host: LeoHostID
    var path: String
    var row: String?
    var side: Int

    static func parse(_ text: String) -> Result<Self, LeoEditorFixtureError> {
        guard let colon = text.firstIndex(of: ":") else {
            return .failure(.invalidSpec("\"\(text)\" is not <host>:<abs file>[?row=<agent>&side=<0|1>]"))
        }
        let hostName = String(text[..<colon])
        var path = String(text[text.index(after: colon)...])
        var row: String?
        var side = 0
        // The query starts at the last `?` whose tail is `key=value` pairs; a `?` in the path stays.
        if let mark = path.lastIndex(of: "?"), path[path.index(after: mark)...].contains("=") {
            for pair in path[path.index(after: mark)...].split(separator: "&", omittingEmptySubsequences: false) {
                let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { return .failure(.invalidSpec("\"\(pair)\" is not key=value")) }
                switch parts[0] {
                case "row": row = String(parts[1])
                case "side":
                    guard let value = Int(parts[1]), (0...1).contains(value) else {
                        return .failure(.invalidSpec("side=\"\(parts[1])\" is not 0 or 1"))
                    }
                    side = value
                default: return .failure(.invalidSpec("unknown key \"\(parts[0])\""))
                }
            }
            path = String(path[..<mark])
        }
        guard !hostName.isEmpty else { return .failure(.invalidSpec("\"\(text)\" names no host")) }
        guard path.hasPrefix("/"), path.count > 1, !path.split(separator: "/").contains("..") else {
            return .failure(.invalidSpec("\"\(path)\" is not an absolute path"))
        }
        let host: LeoHostID = hostName == "local" ? .local : .remote(hostName)
        return .success(Self(host: host, path: path, row: row?.isEmpty == false ? row : nil, side: side))
    }

    static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Self? {
        guard let text = environment[LeoEditorFixture.environmentKey] else { return nil }
        switch parse(text) {
        case .success(let spec): return spec
        case .failure(let error):
            LeoEditorFixture.logger.error("\(error.description, privacy: .public)")
            return nil
        }
    }
}

/// One thing the capture script asks the fixture to do: `verb` or `verb:argument`.
struct LeoEditorFixtureStep: Equatable {
    var verb: String
    var argument: String?

    static func parse(_ text: String) -> Result<Self, LeoEditorFixtureError> {
        guard !text.isEmpty else { return .failure(.invalidStep("an empty step")) }
        guard let colon = text.firstIndex(of: ":") else { return .success(Self(verb: text, argument: nil)) }
        return .success(Self(verb: String(text[..<colon]), argument: String(text[text.index(after: colon)...])))
    }
}

/// DEBUG builds only: opens `LEO_EDITOR_FIXTURE`'s file in a scratch row's editor once the first
/// window is up, then runs the steps `scripts/ide-fixtures/editor-step.sh` posts as distributed
/// notifications, through the same handlers the keys call, so the editor engine can be captured
/// with nothing typed into the app.
///
/// Each verb is a handler in a registry; later steps add a file that registers its verbs
/// (`LeoEditorFixture+BaseVerbs.swift` is the model) instead of editing this one.
@MainActor final class LeoEditorFixture {
    nonisolated static let environmentKey = "LEO_EDITOR_FIXTURE"
    /// Posted with `<sequence>|<step>` (`3|scrollTo:900`) as the notification's object.
    static let stepNotification = Notification.Name("studio.blackpaw.leo.editor-fixture.step")
    nonisolated static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    /// A verb's handler: false rejects its argument.
    typealias Handler = @MainActor (_ argument: String?) async -> Bool

    private var verbs: [String: Handler] = [:]
    private var pending: LeoEditorFixtureSpec?
    private var receiver: StepReceiver?
    private var queue: Task<Void, Never>?

    init(spec: LeoEditorFixtureSpec? = LeoEditorFixtureSpec.fromEnvironment()) {
        pending = spec
    }

    func register(_ verb: String, handler: @escaping Handler) {
        verbs[verb] = handler
    }

    /// Runs `step`'s handler; false for an unknown verb or a rejected argument.
    func perform(_ step: LeoEditorFixtureStep) async -> Bool {
        guard let handler = verbs[step.verb] else {
            Self.logger.error("editor fixture: no verb \"\(step.verb, privacy: .public)\"")
            return false
        }
        let accepted = await handler(step.argument)
        if !accepted {
            Self.logger.error("editor fixture: \"\(step.verb, privacy: .public)\" rejected \"\(step.argument ?? "", privacy: .public)\"")
        }
        return accepted
    }

    /// The first window's session is up: hands the spec to `start` once.
    func windowCameUp(start: (LeoEditorFixtureSpec) -> Void) {
        guard let spec = pending else { return }
        pending = nil
        start(spec)
    }

    /// Runs each posted step, one after another in the order they arrived. Delivered
    /// immediately: a debug app behind the prod Leo would otherwise have steps held back.
    func observeSteps() {
        guard receiver == nil else { return }
        let (stream, continuation) = AsyncStream<LeoEditorFixtureStep>.makeStream()
        queue = Task { [weak self] in
            for await step in stream {
                guard let self else { return }
                _ = await perform(step)
            }
        }
        let receiver = StepReceiver(continuation: continuation)
        DistributedNotificationCenter.default().addObserver(
            receiver, selector: #selector(StepReceiver.received(_:)),
            name: Self.stepNotification, object: nil, suspensionBehavior: .deliverImmediately
        )
        self.receiver = receiver
    }

    private final class StepReceiver: NSObject {
        private let continuation: AsyncStream<LeoEditorFixtureStep>.Continuation

        init(continuation: AsyncStream<LeoEditorFixtureStep>.Continuation) {
            self.continuation = continuation
        }

        deinit { DistributedNotificationCenter.default().removeObserver(self) }

        @objc func received(_ note: Notification) {
            let text = LeoAgentEditFixture.stepText(fromNotificationObject: note.object as? String ?? "")
            switch LeoEditorFixtureStep.parse(text) {
            case .success(let step): continuation.yield(step)
            case .failure(let error): LeoEditorFixture.logger.error("\(error.description, privacy: .public)")
            }
        }
    }
}
#endif
