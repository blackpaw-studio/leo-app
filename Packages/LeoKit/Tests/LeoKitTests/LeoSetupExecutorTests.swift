import Foundation
import Testing

@testable import LeoKit

/// A scripted daemon: it enforces `If-Match` like the real one and records every call.
private actor ScriptedSetupAPI: LeoSetupConfigAPI {
    private(set) var calls: [String] = []
    private(set) var ifMatches: [String] = []
    private var revisionNumber = 1
    private var failures: [String: any Error] = [:]
    private var conflictsOnce: Set<String> = []
    private var conflictsAlways: Set<String> = []
    private var templates: Set<String>
    private var configured: Bool
    private var profiles: Set<String> = []
    private var roles: Set<String> = []
    private var restart = LeoConfigRestartRequired(service: false, agents: true)

    init(templates: Set<String> = ["assistant"], delegationConfigured: Bool = true) {
        self.templates = templates
        configured = delegationConfigured
    }

    var revision: String { "r\(revisionNumber)" }

    func fail(_ call: String, with error: any Error) { failures[call] = error }
    func conflictOnce(_ call: String) { conflictsOnce.insert(call) }
    func conflictAlways(_ call: String) { conflictsAlways.insert(call) }
    func externalChange(templates added: [String] = []) {
        templates.formUnion(added)
        revisionNumber += 1
    }
    func clearFailure(_ call: String) { failures[call] = nil }

    private func write(_ call: String, ifMatch: String, apply: () -> Void = {}) throws -> LeoSetupWriteReply {
        calls.append(call)
        ifMatches.append(ifMatch)
        if conflictsAlways.contains(call) || conflictsOnce.remove(call) != nil {
            revisionNumber += 1
            throw LeoConfigError.conflict(currentRevision: revision)
        }
        if let error = failures[call] { throw error }
        guard ifMatch == revision else { throw LeoConfigError.conflict(currentRevision: revision) }
        apply()
        revisionNumber += 1
        return LeoSetupWriteReply(revision: revision, restartRequired: restart)
    }

    func currentRevision() async throws -> String { calls.append("revision"); return revision }
    func templateNames() async throws -> Set<String> { calls.append("templates"); return templates }
    func delegation() async throws -> LeoDelegationDocument {
        calls.append("delegation")
        return LeoDelegationDocument(
            revision: revision, configured: configured,
            roles: roles.map { LeoDelegationRole(name: $0) }, profiles: profiles.map { LeoDelegationProfile(name: $0) }
        )
    }

    func addTemplate(name: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("addTemplate:\(name)", ifMatch: ifMatch) { templates.insert(name) }
    }
    func updateTemplate(name: String, values: [String: LeoConfigValue], ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("updateTemplate:\(name):\(values.keys.sorted().joined(separator: ","))", ifMatch: ifMatch)
    }
    func duplicateTemplate(name: String, as newName: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("duplicateTemplate:\(name)>\(newName)", ifMatch: ifMatch) { templates.insert(newName) }
    }
    func addProfile(_ name: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("addProfile:\(name)", ifMatch: ifMatch) { profiles.insert(name) }
    }
    func activateProfile(_ name: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("activate:\(name)", ifMatch: ifMatch)
    }
    func addRole(name: String, template: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("addRole:\(name)", ifMatch: ifMatch) { roles.insert(name) }
    }
    func setCell(profile: String, role: String, target: LeoDelegationTarget, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("setCell:\(profile):\(role)", ifMatch: ifMatch)
    }
    func setRoleUseFor(role: String, text: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        try write("useFor:\(role)", ifMatch: ifMatch)
    }
}

private actor SpawnRecorder {
    private(set) var requests: [LeoSpawnRequest] = []
    var error: (any Error)?
    func setError(_ error: any Error?) { self.error = error }
    func spawn(_ request: LeoSpawnRequest) throws -> LeoAgent {
        requests.append(request)
        if let error { throw error }
        return LeoAgent(name: request.name ?? "agent", template: request.template)
    }
}

private actor ProgressLog {
    private(set) var events: [String] = []
    func record(_ index: Int, _ state: LeoSetupItemState) { events.append("\(index):\(state.label)") }
}

private extension LeoSetupItemState {
    var label: String {
        switch self {
        case .pending: "pending"
        case .running: "running"
        case .done: "done"
        case .skipped: "skipped"
        case .failed: "failed"
        }
    }
}

struct LeoSetupExecutorTests {
    private static let coding = LeoTemplateSpec(name: "coding", values: ["harness": .string("claude"), "model": .string("sonnet")])
    private static let review = LeoDelegationTarget(template: "leo-codex-reader", effort: "high")

    private let spawner = SpawnRecorder()

    private func executor(_ api: ScriptedSetupAPI, tracker: LeoConfigRevisionTracker = LeoConfigRevisionTracker()) -> LeoSetupExecutor {
        LeoSetupExecutor(api: api, revisions: tracker, spawn: { [spawner] in try await spawner.spawn($0) })
    }

    private let fullRun: [LeoSetupWrite] = [
        .createTemplate(coding),
        .addProfile("balanced"),
        .activateProfile("balanced"),
        .addRole(name: "review", template: "leo-codex-reader"),
        .setCell(profile: "balanced", role: "review", target: review),
        .setRoleUseFor(role: "review", text: "Reviews."),
        .spawn(LeoSpawnRequest(template: "coding", name: "app")),
    ]

    @Test("role write failure stops before spawn and reports daemon text")
    func roleFailureStopsBeforeSpawn() async {
        let api = ScriptedSetupAPI()
        await api.fail("addRole:review", with: LeoDaemonError.daemon(code: "invalid", message: "template \"leo-codex-reader\" does not exist", matches: []))
        let outcome = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(await spawner.requests.isEmpty)
        #expect(outcome.failure?.message == "template \"leo-codex-reader\" does not exist")
        #expect(outcome.failure?.index == 3)
        #expect(outcome.states[0] == .done && outcome.states[2] == .done)
        #expect(outcome.states[4] == .pending && outcome.states[6] == .pending)
        #expect(!outcome.isComplete)
    }

    @Test("a template is added by name only, then its values are written; revisions chain")
    func templateAddThenUpdate() async {
        let api = ScriptedSetupAPI()
        let outcome = await executor(api).run([.createTemplate(Self.coding)], progress: { _, _ in })
        #expect(await api.calls.filter { $0.hasSuffix("coding") || $0.contains("updateTemplate") } == ["addTemplate:coding", "updateTemplate:coding:harness,model"])
        let matches = await api.ifMatches
        #expect(matches == ["r1", "r2"])
        #expect(outcome.isComplete)
    }

    @Test("a template with no values needs no update")
    func emptyTemplateSkipsUpdate() async {
        let api = ScriptedSetupAPI()
        _ = await executor(api).run([.createTemplate(LeoTemplateSpec(name: "bare", values: [:]))], progress: { _, _ in })
        #expect(await api.calls.contains { $0.hasPrefix("updateTemplate") } == false)
    }

    @Test("writes run templates, then delegation, then spawn, whatever the input order")
    func fixedPhaseOrder() async {
        let api = ScriptedSetupAPI()
        let shuffled = [fullRun[6]] + Array(fullRun[1...5]) + [fullRun[0]]
        let outcome = await executor(api).run(shuffled, progress: { _, _ in })
        let writes = await api.calls.filter { $0 != "delegation" && $0 != "revision" && $0 != "templates" }
        #expect(writes.first == "addTemplate:coding")
        #expect(writes.firstIndex(of: "addProfile:balanced")! < writes.firstIndex(of: "addRole:review")!)
        #expect(await spawner.requests.count == 1)
        #expect(outcome.writes == LeoSetupExecutor.ordered(shuffled))
        #expect(outcome.isComplete)
    }

    @Test("a stale revision is refetched once and the write retried")
    func conflictRetriesOnce() async {
        let api = ScriptedSetupAPI()
        await api.conflictOnce("addProfile:balanced")
        let outcome = await executor(api).run([.addProfile("balanced")], progress: { _, _ in })
        #expect(await api.calls.filter { $0 == "addProfile:balanced" }.count == 2)
        #expect(outcome.isComplete)
    }

    @Test("a second conflict fails visibly instead of looping")
    func secondConflictFails() async {
        let api = ScriptedSetupAPI()
        await api.conflictAlways("addProfile:balanced")
        let outcome = await executor(api).run([.addProfile("balanced"), .activateProfile("balanced")], progress: { _, _ in })
        #expect(await api.calls.filter { $0 == "addProfile:balanced" }.count == 2)
        #expect(outcome.failure?.index == 0)
        #expect(outcome.failure?.message == LeoConfigError.conflict(currentRevision: "").errorDescription)
        #expect(outcome.states[1] == .pending)
    }

    @Test("an item another client created meanwhile is skipped, not duplicated")
    func conflictThenAlreadyThere() async {
        let api = ScriptedSetupAPI()
        await api.conflictOnce("addTemplate:coding")
        await api.externalChange(templates: ["coding"])
        let outcome = await executor(api).run([.createTemplate(Self.coding)], progress: { _, _ in })
        #expect(await api.calls.filter { $0 == "addTemplate:coding" }.count == 1)
        guard case .skipped = outcome.states[0] else { Issue.record("expected skipped, got \(outcome.states[0])"); return }
    }

    @Test("retry resumes from the failed item and repeats nothing")
    func retryResumes() async {
        let api = ScriptedSetupAPI()
        await api.fail("setCell:balanced:review", with: LeoDaemonError.daemon(code: nil, message: "effort rejected", matches: []))
        let first = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(first.failure?.index == 4)
        await api.clearFailure("setCell:balanced:review")
        let before = await api.calls.count
        let second = await executor(api).run(fullRun, resuming: first, progress: { _, _ in })
        let retried = await api.calls.dropFirst(before).filter { !["revision", "delegation", "templates"].contains($0) }
        #expect(retried == ["setCell:balanced:review", "useFor:review"])
        #expect(await spawner.requests.count == 1)
        #expect(second.isComplete)
        #expect(second.agent?.name == "app")
    }

    @Test("a machine with no delegation block skips delegation visibly and still spawns")
    func delegationNotConfigured() async {
        let api = ScriptedSetupAPI(delegationConfigured: false)
        let outcome = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(outcome.delegationUnavailable)
        #expect(outcome.failure == nil)
        for index in 1...5 {
            guard case .skipped(let reason) = outcome.states[index] else { Issue.record("item \(index): \(outcome.states[index])"); return }
            #expect(reason.contains("delegation"))
        }
        #expect(await api.calls.contains { $0.hasPrefix("addProfile") || $0.hasPrefix("addRole") } == false)
        #expect(await spawner.requests.count == 1)
        #expect(outcome.isComplete)
    }

    @Test("a delegation_not_configured error mid-run is treated the same way")
    func delegationNotConfiguredMidRun() async {
        let api = ScriptedSetupAPI()
        await api.fail("addProfile:balanced", with: LeoDaemonError.daemon(code: "delegation_not_configured", message: "delegation not configured", matches: []))
        let outcome = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(outcome.delegationUnavailable && outcome.failure == nil)
        #expect(await spawner.requests.count == 1)
    }

    @Test("a spawn failure keeps the written config and reports the daemon text")
    func spawnFailure() async {
        let api = ScriptedSetupAPI()
        await spawner.setError(LeoDaemonError.daemon(code: nil, message: "claude: command not found", matches: []))
        let outcome = await executor(api).run(fullRun, progress: { _, _ in })
        #expect(outcome.failure?.index == 6)
        #expect(outcome.failure?.message == "claude: command not found")
        #expect(outcome.states[0..<6].allSatisfy { $0 == .done })
        #expect(outcome.agent == nil)
    }

    @Test("the agent's template is a copy of the chosen one with the folder as its workspace")
    func agentTemplate() async {
        let api = ScriptedSetupAPI(templates: ["assistant", "coding"])
        let writes: [LeoSetupWrite] = [
            .createAgentTemplate(name: "app", from: "coding", workspace: "/x/app"),
            .spawn(LeoSpawnRequest(template: "app", name: "app")),
        ]
        let outcome = await executor(api).run(writes, progress: { _, _ in })
        #expect(await api.calls.filter { $0.contains("app") } == ["duplicateTemplate:coding>app", "updateTemplate:app:workspace"])
        #expect(await spawner.requests == [LeoSpawnRequest(template: "app", name: "app")])
        #expect(outcome.isComplete)
    }

    @Test("kept items are reported as skipped and never touch the daemon")
    func keptItems() async {
        let api = ScriptedSetupAPI()
        let outcome = await executor(api).run([.kept(LeoSetupKept(item: "coding", reason: "template already exists"))], progress: { _, _ in })
        #expect(outcome.states == [.skipped("template already exists")])
        #expect(await api.calls.isEmpty)
    }

    @Test("progress reports each item running then settled, in order")
    func progressEvents() async {
        let api = ScriptedSetupAPI()
        let log = ProgressLog()
        let events = LockedBox<[(Int, LeoSetupItemState)]>([])
        _ = await executor(api).run([.addProfile("p"), .activateProfile("p")], progress: { index, state in events.mutate { $0.append((index, state)) } })
        for (index, state) in events.value { await log.record(index, state) }
        #expect(await log.events == ["0:running", "0:done", "1:running", "1:done"])
    }

    @Test("the shared tracker learns each write so other panes don't see a conflict")
    func trackerRecordsWrites() async {
        let api = ScriptedSetupAPI()
        let tracker = LeoConfigRevisionTracker()
        _ = await executor(api, tracker: tracker).run([.addProfile("a"), .addProfile("b")], progress: { _, _ in })
        #expect(tracker.resolve("r1") == "r3")
    }

    @Test("restart-required flags from the daemon are collected")
    func restartCollected() async {
        let api = ScriptedSetupAPI()
        let outcome = await executor(api).run([.addProfile("a")], progress: { _, _ in })
        #expect(outcome.restartRequired.agents)
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value { lock.withLock { stored } }
    func mutate(_ body: (inout Value) -> Void) { lock.withLock { body(&stored) } }
}
