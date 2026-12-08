#if DEBUG
import Foundation
import OSLog
import LeoKit

enum LeoNavigationFixtureError: Error, Equatable, CustomStringConvertible {
    case invalidSpec(String)
    case invalidStep(String)

    var description: String {
        switch self {
        case .invalidSpec(let reason): "LEO_NAV_FIXTURE ignored: \(reason)"
        case .invalidStep(let reason): "nav fixture step ignored: \(reason)"
        }
    }
}

/// `LEO_NAV_FIXTURE=<host>:<abs workspace>?row=<agent>&open=<rel path>`: the folder the scratch
/// row browses (Quick Open lists it), the row to show it on, and a file to open first. `host`
/// is `local` or a machine's name.
struct LeoNavigationFixtureSpec: Equatable {
    var host: LeoHostID
    var workspace: String
    var row: String?
    var open: String?

    static func parse(_ text: String) -> Result<Self, LeoNavigationFixtureError> {
        guard let colon = text.firstIndex(of: ":") else {
            return .failure(.invalidSpec("\"\(text)\" is not <host>:<abs workspace>[?row=<agent>&open=<rel>]"))
        }
        let hostName = String(text[..<colon])
        var path = String(text[text.index(after: colon)...])
        var row: String?
        var open: String?
        // The query starts at the last `?` whose tail is `key=value` pairs; a `?` in the path stays.
        if let mark = path.lastIndex(of: "?"), path[path.index(after: mark)...].contains("=") {
            for pair in path[path.index(after: mark)...].split(separator: "&", omittingEmptySubsequences: false) {
                let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { return .failure(.invalidSpec("\"\(pair)\" is not key=value")) }
                switch parts[0] {
                case "row": row = String(parts[1])
                case "open": open = String(parts[1])
                default: return .failure(.invalidSpec("unknown key \"\(parts[0])\""))
                }
            }
            path = String(path[..<mark])
        }
        guard !hostName.isEmpty else { return .failure(.invalidSpec("\"\(text)\" names no host")) }
        guard path.hasPrefix("/"), path.count > 1 else {
            return .failure(.invalidSpec("\"\(path)\" is not an absolute path"))
        }
        if let open, open.isEmpty || open.hasPrefix("/") {
            return .failure(.invalidSpec("open=\"\(open)\" is not a relative path"))
        }
        let host: LeoHostID = hostName == "local" ? .local : .remote(hostName)
        return .success(Self(host: host, workspace: path, row: row?.isEmpty == false ? row : nil, open: open))
    }

    static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Self? {
        guard let text = environment[LeoNavigationFixture.environmentKey] else { return nil }
        switch parse(text) {
        case .success(let spec): return spec
        case .failure(let error):
            LeoNavigationFixture.logger.error("\(error.description, privacy: .public)")
            return nil
        }
    }
}

/// One thing the capture script asks the fixture to do: `verb` or `verb:argument`.
struct LeoNavigationFixtureStep: Equatable {
    var verb: String
    var argument: String?

    static func parse(_ text: String) -> Result<Self, LeoNavigationFixtureError> {
        guard !text.isEmpty else { return .failure(.invalidStep("an empty step")) }
        guard let colon = text.firstIndex(of: ":") else { return .success(Self(verb: text, argument: nil)) }
        return .success(Self(verb: String(text[..<colon]), argument: String(text[text.index(after: colon)...])))
    }
}

/// DEBUG builds only: shows `LEO_NAV_FIXTURE`'s workspace on a scratch row once the first window
/// is up, then runs the steps `scripts/ide-fixtures/nav-step.sh` posts as distributed
/// notifications, through the same handlers the keys call, so Quick Open and the rest of the
/// navigation can be captured with nothing typed into the app.
///
/// Each verb is a handler in a registry, so a later step adds a file that registers its verbs
/// (`LeoNavigationFixture+QuickOpen.swift` is the model) instead of editing this one.
@MainActor final class LeoNavigationFixture {
    static let environmentKey = "LEO_NAV_FIXTURE"
    /// Posted with `<sequence>|<step>` (`3|query:lettabs`) as the notification's object.
    static let stepNotification = Notification.Name("studio.blackpaw.leo.nav-fixture.step")
    nonisolated static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    /// A verb's handler: false rejects its argument.
    typealias Handler = @MainActor (_ argument: String?) async -> Bool

    private var verbs: [String: Handler] = [:]
    private var pending: LeoNavigationFixtureSpec?
    private var receiver: StepReceiver?
    private var queue: Task<Void, Never>?
    private var continuation: AsyncStream<LeoNavigationFixtureStep>.Continuation?

    init(spec: LeoNavigationFixtureSpec? = LeoNavigationFixtureSpec.fromEnvironment()) {
        pending = spec
    }

    func register(_ verb: String, handler: @escaping Handler) {
        verbs[verb] = handler
    }

    /// Runs `step`'s handler; false for an unknown verb or a rejected argument.
    func perform(_ step: LeoNavigationFixtureStep) async -> Bool {
        guard let handler = verbs[step.verb] else {
            Self.logger.error("nav fixture: no verb \"\(step.verb, privacy: .public)\"")
            return false
        }
        let accepted = await handler(step.argument)
        if !accepted {
            Self.logger.error("nav fixture: \"\(step.verb, privacy: .public)\" rejected \"\(step.argument ?? "", privacy: .public)\"")
        }
        return accepted
    }

    /// The first window's session is up: hands the spec to `start` once.
    func windowCameUp(start: (LeoNavigationFixtureSpec) -> Void) {
        guard let spec = pending else { return }
        pending = nil
        start(spec)
    }

    /// Runs each posted step, one after another in the order they arrived. Delivered
    /// immediately: a debug app behind the prod Leo would otherwise have steps held back.
    func observeSteps() {
        guard receiver == nil else { return }
        let (stream, continuation) = AsyncStream<LeoNavigationFixtureStep>.makeStream()
        self.continuation = continuation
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
        private let continuation: AsyncStream<LeoNavigationFixtureStep>.Continuation

        init(continuation: AsyncStream<LeoNavigationFixtureStep>.Continuation) {
            self.continuation = continuation
        }

        deinit { DistributedNotificationCenter.default().removeObserver(self) }

        @objc func received(_ note: Notification) {
            let text = LeoAgentEditFixture.stepText(fromNotificationObject: note.object as? String ?? "")
            switch LeoNavigationFixtureStep.parse(text) {
            case .success(let step): continuation.yield(step)
            case .failure(let error): LeoNavigationFixture.logger.error("\(error.description, privacy: .public)")
            }
        }
    }
}
#endif
