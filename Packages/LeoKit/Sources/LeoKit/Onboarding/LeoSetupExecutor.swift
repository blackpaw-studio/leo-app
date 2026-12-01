import Foundation

public enum LeoSetupItemState: Equatable, Sendable {
    case pending
    case running
    case done
    /// Left alone, with the reason shown in the summary.
    case skipped(String)
    case failed(String)
}

public struct LeoSetupOutcome: Equatable, Sendable {
    /// The writes in the order they ran; `states` lines up with them.
    public let writes: [LeoSetupWrite]
    public let states: [LeoSetupItemState]
    public let agent: LeoAgent?
    public let restartRequired: LeoConfigRestartRequired
    /// The daemon has no `delegation:` block and no route creates one, so the
    /// delegation items were skipped.
    public let delegationUnavailable: Bool

    public var failure: (index: Int, message: String)? {
        for (index, state) in states.enumerated() {
            if case .failed(let message) = state { return (index, message) }
        }
        return nil
    }

    public var isComplete: Bool {
        states.allSatisfy {
            switch $0 {
            case .done, .skipped: true
            case .pending, .running, .failed: false
            }
        }
    }

    public static func == (lhs: LeoSetupOutcome, rhs: LeoSetupOutcome) -> Bool {
        lhs.writes == rhs.writes && lhs.states == rhs.states && lhs.agent == rhs.agent
            && lhs.restartRequired == rhs.restartRequired && lhs.delegationUnavailable == rhs.delegationUnavailable
    }
}

/// Runs setup's writes against the daemon, fixed order: templates, then
/// delegation, then spawn. It stops at the first failure, keeps the daemon's
/// text, and never rolls back what was written (it is valid config). `run`
/// again with the previous outcome resumes from the failed item.
public struct LeoSetupExecutor: Sendable {
    static let delegationUnavailableReason =
        "Delegation isn't set up on this machine yet, and the app can't create its delegation block. Add a delegation: block to leo.yaml, then run Set Up Leo again."

    private let api: any LeoSetupConfigAPI
    private let revisions: LeoConfigRevisionTracker
    private let spawn: @Sendable (LeoSpawnRequest) async throws -> LeoAgent

    public init(
        api: any LeoSetupConfigAPI, revisions: LeoConfigRevisionTracker = LeoConfigRevisionTracker(),
        spawn: @escaping @Sendable (LeoSpawnRequest) async throws -> LeoAgent
    ) {
        self.api = api
        self.revisions = revisions
        self.spawn = spawn
    }

    public init(
        client: any LeoConfigClient, revisions: LeoConfigRevisionTracker = LeoConfigRevisionTracker(),
        spawn: @escaping @Sendable (LeoSpawnRequest) async throws -> LeoAgent
    ) {
        self.init(api: LeoConfigClientSetupAPI(client), revisions: revisions, spawn: spawn)
    }

    /// The order the writes run in (and `progress` indexes by): by phase, then as given.
    public static func ordered(_ writes: [LeoSetupWrite]) -> [LeoSetupWrite] {
        writes.enumerated().sorted { ($0.element.phase.rawValue, $0.offset) < ($1.element.phase.rawValue, $1.offset) }.map(\.element)
    }

    public func run(
        _ writes: [LeoSetupWrite], resuming previous: LeoSetupOutcome? = nil, progress: @escaping (Int, LeoSetupItemState) -> Void
    ) async -> LeoSetupOutcome {
        let run = Run(writes: Self.ordered(writes), previous: previous, executor: self, progress: progress)
        await run.execute()
        return run.outcome
    }

    // MARK: one run

    private final class Run {
        let writes: [LeoSetupWrite]
        let executor: LeoSetupExecutor
        let progress: (Int, LeoSetupItemState) -> Void
        var states: [LeoSetupItemState]
        var agent: LeoAgent?
        var restart = LeoConfigRestartRequired()
        var isDelegationUnavailable = false
        var revision: String?

        init(writes: [LeoSetupWrite], previous: LeoSetupOutcome?, executor: LeoSetupExecutor, progress: @escaping (Int, LeoSetupItemState) -> Void) {
            self.writes = writes
            self.executor = executor
            self.progress = progress
            if let previous, previous.writes == writes {
                states = previous.states.map { state in
                    switch state {
                    case .failed, .running: .pending
                    default: state
                    }
                }
                agent = previous.agent
                restart = previous.restartRequired
                isDelegationUnavailable = previous.delegationUnavailable
            } else {
                states = Array(repeating: .pending, count: writes.count)
            }
        }

        var outcome: LeoSetupOutcome {
            LeoSetupOutcome(
                writes: writes, states: states, agent: agent, restartRequired: restart, delegationUnavailable: isDelegationUnavailable
            )
        }

        func execute() async {
            var hasCheckedDelegation = false
            for index in writes.indices {
                guard states[index] == .pending else { continue }
                let write = writes[index]
                if case .kept(let kept) = write {
                    set(index, .skipped(kept.reason))
                    continue
                }
                if write.phase == .delegation {
                    if !hasCheckedDelegation { await checkDelegation() }
                    hasCheckedDelegation = true
                    if isDelegationUnavailable {
                        set(index, .skipped(LeoSetupExecutor.delegationUnavailableReason))
                        continue
                    }
                }
                set(index, .running)
                do {
                    set(index, try await perform(write))
                } catch let error as LeoDaemonError where write.phase == .delegation && error.isDelegationNotConfigured {
                    isDelegationUnavailable = true
                    set(index, .skipped(LeoSetupExecutor.delegationUnavailableReason))
                } catch {
                    set(index, .failed(Self.describe(error)))
                    return
                }
            }
        }

        private func set(_ index: Int, _ state: LeoSetupItemState) {
            states[index] = state
            progress(index, state)
        }

        private func checkDelegation() async {
            if let document = try? await executor.api.delegation(), !document.configured { isDelegationUnavailable = true }
        }

        private func perform(_ write: LeoSetupWrite) async throws -> LeoSetupItemState {
            switch write {
            case .createTemplate(let spec):
                guard try await send(alreadyApplied: { [self] in try await templateExists(spec.name) }, { try await $0.addTemplate(name: spec.name, ifMatch: $1) }) else {
                    return .skipped("template already exists")
                }
                return try await update(template: spec.name, values: spec.values)
            case .createAgentTemplate(let name, let base, let workspace):
                _ = try await send({ try await $0.duplicateTemplate(name: base, as: name, ifMatch: $1) })
                return try await update(template: name, values: ["workspace": .string(workspace)])
            case .addProfile(let name):
                return try await settle(alreadyApplied: { [self] in try await profileExists(name) }, { try await $0.addProfile(name, ifMatch: $1) })
            case .activateProfile(let name):
                return try await settle { try await $0.activateProfile(name, ifMatch: $1) }
            case .addRole(let name, let template):
                return try await settle(alreadyApplied: { [self] in try await roleExists(name) }, { try await $0.addRole(name: name, template: template, ifMatch: $1) })
            case .setCell(let profile, let role, let target):
                return try await settle { try await $0.setCell(profile: profile, role: role, target: target, ifMatch: $1) }
            case .setRoleUseFor(let role, let text):
                return try await settle { try await $0.setRoleUseFor(role: role, text: text, ifMatch: $1) }
            case .spawn(let request):
                agent = try await executor.spawn(request)
                return .done
            case .kept(let kept):
                return .skipped(kept.reason)
            }
        }

        private func update(template: String, values: [String: LeoConfigValue]) async throws -> LeoSetupItemState {
            guard !values.isEmpty else { return .done }
            return try await settle { try await $0.updateTemplate(name: template, values: values, ifMatch: $1) }
        }

        private func settle(
            alreadyApplied: (() async throws -> Bool)? = nil, _ operation: (any LeoSetupConfigAPI, String) async throws -> LeoSetupWriteReply
        ) async throws -> LeoSetupItemState {
            try await send(alreadyApplied: alreadyApplied, operation) ? .done : .skipped("changed on the machine in the meantime; already there")
        }

        /// One revision-gated write. A stale revision is refetched once; if the
        /// item turned up meanwhile it counts as applied elsewhere (returns false),
        /// otherwise the write is retried a single time and a second conflict surfaces.
        @discardableResult
        private func send(
            alreadyApplied: (() async throws -> Bool)? = nil, _ operation: (any LeoSetupConfigAPI, String) async throws -> LeoSetupWriteReply
        ) async throws -> Bool {
            let api = executor.api
            for attempt in 0...1 {
                let base = executor.revisions.resolve(try await currentRevision())
                do {
                    let reply = try await operation(api, base)
                    executor.revisions.recordWrite(from: base, to: reply.revision)
                    revision = reply.revision
                    restart = LeoConfigRestartRequired(
                        service: restart.service || reply.restartRequired.service, agents: restart.agents || reply.restartRequired.agents
                    )
                    return true
                } catch LeoConfigError.conflict where attempt == 0 {
                    revision = nil
                    if let alreadyApplied, try await alreadyApplied() { return false }
                }
            }
            throw LeoConfigError.conflict(currentRevision: revision ?? "")
        }

        private func currentRevision() async throws -> String {
            if let revision { return revision }
            let fresh = try await executor.api.currentRevision()
            revision = fresh
            return fresh
        }

        private func templateExists(_ name: String) async throws -> Bool { try await executor.api.templateNames().contains(name) }
        private func profileExists(_ name: String) async throws -> Bool { try await executor.api.delegation().profiles.contains { $0.name == name } }
        private func roleExists(_ name: String) async throws -> Bool { try await executor.api.delegation().roles.contains { $0.name == name && $0.declared } }

        static func describe(_ error: any Error) -> String {
            if case LeoConfigError.invalid(let errors) = error, !errors.isEmpty {
                return errors.map(\.message).joined(separator: "; ")
            }
            return (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        }
    }
}

extension LeoDaemonError {
    fileprivate var isDelegationNotConfigured: Bool {
        if case .daemon(let code, _, _) = self { code == "delegation_not_configured" } else { false }
    }
}
